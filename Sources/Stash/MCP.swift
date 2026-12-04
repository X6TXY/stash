import AppKit

/// `Stash --mcp`: a Model Context Protocol server on stdin/stdout that lets AI tools (Claude, Cursor, …)
/// read the clipboard history. It only answers while "Share History with AI Tools" is on in the Stash menu,
/// and it never sees images or clips copied from ignored apps (those are not stored at all).
enum MCPServer {
    static let enabledKey = "mcpEnabled"
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static func run() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        while let line = readLine(strippingNewline: true) {
            guard let data = line.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let method = msg["method"] as? String else { continue }
            let id = msg["id"]
            let params = msg["params"] as? [String: Any] ?? [:]
            guard id != nil else { continue } // notifications need no answer
            switch method {
            case "initialize":
                let version = params["protocolVersion"] as? String ?? "2025-06-18"
                reply(id, result: ["protocolVersion": version,
                                   "capabilities": ["tools": [:]],
                                   "serverInfo": ["name": "stash", "version": "0.2"],
                                   "instructions": "Clipboard history from the Stash app on this Mac. Use search_clips or recent_clips to find something the user copied earlier."])
            case "ping":
                reply(id, result: [:])
            case "tools/list":
                reply(id, result: ["tools": tools])
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let args = params["arguments"] as? [String: Any] ?? [:]
                let (text, isError) = call(name, args)
                reply(id, result: ["content": [["type": "text", "text": text]], "isError": isError])
            default:
                reply(id, error: ["code": -32601, "message": "Method not found: \(method)"])
            }
        }
        exit(0)
    }

    private static func reply(_ id: Any?, result: [String: Any]? = nil, error: [String: Any]? = nil) {
        var out: [String: Any] = ["jsonrpc": "2.0", "id": id ?? NSNull()]
        if let result { out["result"] = result }
        if let error { out["error"] = error }
        if let data = try? JSONSerialization.data(withJSONObject: out), let s = String(data: data, encoding: .utf8) {
            print(s)
        }
    }

    private static let tools: [[String: Any]] = [
        ["name": "recent_clips",
         "description": "The most recently copied items, newest first.",
         "inputSchema": ["type": "object", "properties": [
             "limit": ["type": "integer", "description": "How many (default 20, max 200)"],
             "kind": ["type": "string", "enum": ["text", "link", "color", "file", "image"], "description": "Only this kind"],
         ]]],
        ["name": "search_clips",
         "description": "Search the clipboard history by text, source app and age.",
         "inputSchema": ["type": "object", "required": ["query"], "properties": [
             "query": ["type": "string", "description": "Text to look for (case-insensitive)"],
             "app": ["type": "string", "description": "Only clips copied from this app, e.g. Safari"],
             "days": ["type": "integer", "description": "Only clips from the last N days"],
             "limit": ["type": "integer", "description": "How many (default 20, max 200)"],
         ]]],
        ["name": "get_clip",
         "description": "The full content of one clip, by the id the other tools return.",
         "inputSchema": ["type": "object", "required": ["id"], "properties": ["id": ["type": "string"]]]],
        ["name": "list_pinboards",
         "description": "Pinned clips and the user's pinboards with their clips.",
         "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "copy_to_clipboard",
         "description": "Put text on the Mac clipboard (it also lands in Stash) so the user can paste it.",
         "inputSchema": ["type": "object", "required": ["text"], "properties": ["text": ["type": "string"]]]],
    ]

    private static func load() -> [Clip] {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Stash/history.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Clip].self, from: data)) ?? []
    }

    private static func call(_ name: String, _ args: [String: Any]) -> (String, Bool) {
        guard isEnabled else {
            return ("Sharing is off. Ask the user to turn on “Share History with AI Tools” in the Stash menu (right-click the menu bar icon).", true)
        }
        let limit = min(200, max(1, args["limit"] as? Int ?? 20))
        let clips = load()
        switch name {
        case "recent_clips":
            let kind = args["kind"] as? String
            return (render(clips.filter { kind == nil || $0.kind.rawValue == kind }.prefix(limit)), false)
        case "search_clips":
            let q = args["query"] as? String ?? ""
            let app = args["app"] as? String
            let cutoff = (args["days"] as? Int).map { Date().addingTimeInterval(-Double($0) * 86_400) }
            let hits = clips.filter { c in
                if let app, c.appName?.localizedCaseInsensitiveCompare(app) != .orderedSame { return false }
                if let cutoff, c.date < cutoff { return false }
                return q.isEmpty || content(c).localizedCaseInsensitiveContains(q)
            }
            return (hits.isEmpty ? "No clips match." : render(hits.prefix(limit)), false)
        case "get_clip":
            guard let id = args["id"] as? String, let c = clips.first(where: { $0.id.uuidString == id }) else {
                return ("No clip with that id.", true)
            }
            return (header(c) + "\n" + content(c), false)
        case "list_pinboards":
            var out: [String] = []
            let pinned = clips.filter(\.pinned)
            if !pinned.isEmpty { out.append("## Pinned\n" + render(pinned[...])) }
            for board in Set(clips.compactMap(\.board)).sorted() {
                out.append("## \(board)\n" + render(clips.filter { $0.board == board }[...]))
            }
            return (out.isEmpty ? "No pinned clips or pinboards." : out.joined(separator: "\n\n"), false)
        case "copy_to_clipboard":
            guard let text = args["text"] as? String else { return ("Missing text.", true) }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            return ("Copied \(text.count) characters to the clipboard.", false)
        default:
            return ("Unknown tool \(name).", true)
        }
    }

    private static func content(_ c: Clip) -> String {
        switch c.kind {
        case .file: return (c.files ?? []).joined(separator: "\n")
        case .image: return "[image \(c.text ?? "")]"
        default: return c.text ?? ""
        }
    }

    private static func header(_ c: Clip) -> String {
        let f = ISO8601DateFormatter()
        var parts = ["id: \(c.id.uuidString)", c.kind.rawValue, f.string(from: c.date)]
        if let app = c.appName { parts.append("from \(app)") }
        if c.pinned { parts.append("pinned") }
        if let b = c.board { parts.append("board \(b)") }
        return parts.joined(separator: " · ")
    }

    private static func render(_ clips: ArraySlice<Clip>) -> String {
        clips.map { c in
            var body = content(c)
            if body.count > 1500 { body = String(body.prefix(1500)) + " … (truncated, use get_clip)" }
            return "--- " + header(c) + "\n" + body
        }.joined(separator: "\n")
    }
}
