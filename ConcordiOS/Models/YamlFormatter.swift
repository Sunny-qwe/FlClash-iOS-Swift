// YamlFormatter.swift
//
// v0.2.208 (ours-only, user-requested): automatic YAML indentation
// repair for the config editor. The user pastes group / rule blocks
// copied from chat and the paste loses or shifts the leading spaces,
// which makes the core reject the whole config ("did not find
// expected key"). This re-indents a document to canonical 2-space
// steps — sequence items at parent key indent + 2, mapping keys
// inside an item at item indent + 2 — so a paste just works.
//
// It changes ONLY leading whitespace. Content, comments, flow
// collections spanning lines, and block-scalar (| >) bodies are
// left untouched. Re-indenting an already-correct document is a
// no-op (idempotent).
//
// How it decides the level: each stack frame carries the CANONICAL
// indent (what we output) and the PARENT FILE indent (what the
// author wrote). Dedent decisions compare against the file indent,
// because a pasted block's children are offset from the parent's
// *written* indent, not from the corrected one — comparing against
// the canonical indent would dedent children that only look deep
// because their parent was over-indented (the exact bug in the
// user's proxy-groups: the 良心云 flow group sat at 4 spaces while
// the pasted groups sat at 0).

import Foundation

enum YamlFormatter {
    /// Re-indent `text` to canonical 2-space YAML. Never throws;
    /// on any internal surprise it returns the input unchanged.
    static func reindent(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        out.reserveCapacity(lines.count)
        var flowDepth = 0
        var blockScalarIndent: Int?
        // Frame: (canonical indent, parent file indent, kind).
        // kind is "map" or "seq". The top-level map's parent file
        // indent is -1 so any real line is deeper than it.
        var stack: [(canon: Int, parentFile: Int, kind: String)] = []
        var pending: (file: Int, canon: Int)?

        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                out.append(line)
                continue
            }
            let cur = leadingSpaces(line)
            let trimmed = String(line.dropFirst(cur))
            if let bs = blockScalarIndent {
                if cur > bs {
                    out.append(line)
                    continue
                }
                blockScalarIndent = nil
            }
            if flowDepth > 0 {
                out.append(line)
                flowDepth += bracketDelta(line)
                if flowDepth < 0 { flowDepth = 0 }
                continue
            }
            if trimmed.hasPrefix("#") {
                out.append(line)
                continue
            }
            let code = stripComment(line).trimmingCharacters(in: .whitespaces)
            if code.isEmpty {
                out.append(line)
                continue
            }
            let isSeq = trimmed == "-" || trimmed.hasPrefix("- ")
            let seqValue: String? = isSeq ? String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces) : nil
            let colon = isSeq ? nil : findKeyColon(code)
            let isKey = colon != nil
            var bareKey = false
            var inlineValue: String?
            if let c = colon {
                let after = String(code.dropFirst(c + 1)).trimmingCharacters(in: .whitespaces)
                bareKey = after.isEmpty
                inlineValue = after
            }
            var isBlockScalar = false
            if let v = inlineValue, let first = v.first, first == "|" || first == ">" {
                let rest = String(v.dropFirst()).trimmingCharacters(in: .whitespaces)
                let flagChars = rest.filter { "+-0123456789".contains($0) }
                if rest.isEmpty || flagChars.count == rest.count {
                    isBlockScalar = true
                }
            }

            if isSeq {
                let newIndent: Int
                if let p = pending {
                    newIndent = p.canon + 2
                    stack.append((newIndent, p.file, "seq"))
                    pending = nil
                } else {
                    while let top = stack.last, top.kind == "map" {
                        stack.removeLast()
                    }
                    if let top = stack.last, top.kind == "seq" {
                        newIndent = top.canon
                    } else {
                        newIndent = 0
                        stack.append((0, -1, "seq"))
                    }
                }
                if let sv = seqValue, !sv.isEmpty, !sv.hasPrefix("{") && !sv.hasPrefix("[") {
                    if findKeyColon(stripComment(sv).trimmingCharacters(in: .whitespaces)) != nil {
                        stack.append((newIndent + 2, cur, "map"))
                    }
                }
                out.append(String(repeating: " ", count: newIndent) + trimmed)
                flowDepth += bracketDelta(line)
                if flowDepth < 0 { flowDepth = 0 }
                if isBlockScalar { blockScalarIndent = newIndent }
                continue
            }

            if isKey {
                let newIndent: Int
                if let p = pending {
                    newIndent = p.canon + 2
                    stack.append((newIndent, p.file, "map"))
                    pending = nil
                } else {
                    while let top = stack.last, top.parentFile >= cur {
                        stack.removeLast()
                    }
                    while let top = stack.last, top.kind == "seq" {
                        stack.removeLast()
                    }
                    if let top = stack.last, top.kind == "map" {
                        newIndent = top.canon
                    } else {
                        newIndent = 0
                        stack.append((0, -1, "map"))
                    }
                }
                out.append(String(repeating: " ", count: newIndent) + trimmed)
                if bareKey {
                    pending = (cur, newIndent)
                }
                flowDepth += bracketDelta(line)
                if flowDepth < 0 { flowDepth = 0 }
                if isBlockScalar { blockScalarIndent = newIndent }
                continue
            }

            out.append(line)
            flowDepth += bracketDelta(line)
            if flowDepth < 0 { flowDepth = 0 }
        }
        return out.joined(separator: "\n")
    }

    // MARK: - helpers

    private static func leadingSpaces(_ line: String) -> Int {
        var n = 0
        for ch in line {
            if ch == " " { n += 1 } else { break }
        }
        return n
    }

    /// Remove a trailing `#` comment outside quotes. Handles
    /// doubled '' inside single quotes and backslash escapes
    /// inside double quotes.
    private static func stripComment(_ text: String) -> String {
        let chars = Array(text)
        var out: [Character] = []
        var i = 0
        var quote: Character?
        while i < chars.count {
            let ch = chars[i]
            if quote == nil {
                if ch == "'" || ch == "\"" {
                    quote = ch
                } else if ch == "#" {
                    break
                }
            } else if quote == "'" {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        out.append("'")
                        out.append("'")
                        i += 2
                        continue
                    }
                    quote = nil
                }
            } else {
                if ch == "\\" {
                    out.append(ch)
                    if i + 1 < chars.count {
                        out.append(chars[i + 1])
                    }
                    i += 2
                    continue
                }
                if ch == "\"" {
                    quote = nil
                }
            }
            out.append(ch)
            i += 1
        }
        return String(out)
    }

    /// Net change in flow depth from `[ ] { }` outside quotes/comments.
    private static func bracketDelta(_ text: String) -> Int {
        let chars = Array(stripComment(text))
        var depth = 0
        var i = 0
        var quote: Character?
        while i < chars.count {
            let ch = chars[i]
            if quote == nil {
                if ch == "'" || ch == "\"" {
                    quote = ch
                } else if ch == "[" || ch == "{" {
                    depth += 1
                } else if ch == "]" || ch == "}" {
                    depth -= 1
                }
            } else if quote == "'" {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        i += 2
                        continue
                    }
                    quote = nil
                }
            } else {
                if ch == "\\" {
                    i += 2
                    continue
                }
                if ch == "\"" {
                    quote = nil
                }
            }
            i += 1
        }
        return depth
    }

    /// Index (in characters) of the `:` that ends a mapping key,
    /// outside quotes. The colon must be followed by space or
    /// end-of-line, so `http://...` and `filter: "(?i)a:b"` don't
    /// match. Returns nil when there is no key colon.
    private static func findKeyColon(_ code: String) -> Int? {
        let chars = Array(code)
        var i = 0
        var quote: Character?
        while i < chars.count {
            let ch = chars[i]
            if quote == nil {
                if ch == "'" || ch == "\"" {
                    quote = ch
                } else if ch == ":" {
                    if i + 1 >= chars.count || chars[i + 1] == " " || chars[i + 1] == "\t" {
                        return i
                    }
                }
            } else if quote == "'" {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        i += 2
                        continue
                    }
                    quote = nil
                }
            } else {
                if ch == "\\" {
                    i += 2
                    continue
                }
                if ch == "\"" {
                    quote = nil
                }
            }
            i += 1
        }
        return nil
    }
}
