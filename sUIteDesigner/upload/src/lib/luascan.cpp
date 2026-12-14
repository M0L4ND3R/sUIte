// Lua lexer and static policy checks for custom code (see luascan.h).
#include "luascan.h"

#include <algorithm>
#include <set>

namespace sui {
namespace {

enum class TK { Name, Keyword, Number, String, Op };

struct Tok {
    TK kind;
    std::string text;   // names, keywords, operators; for strings the decoded content
    int line;
};

const std::set<std::string>& Keywords() {
    static const std::set<std::string> k = {"and",   "break", "do",  "else", "elseif", "end",    "false",
                                            "for",   "function", "if", "in", "local",  "nil",    "not",
                                            "or",    "repeat", "return", "then", "true", "until", "while"};
    return k;
}

std::string Lower(std::string s) {
    for (char& c : s) {
        if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
    }
    return s;
}

class Lexer {
public:
    Lexer(const std::string& s, const CodePolicy& p, Report& r, const std::string& where)
        : s_(s), p_(p), r_(r), where_(where) {}

    // False on a lexical error (already reported).
    bool Run(std::vector<Tok>& out) {
        while (i_ < s_.size()) {
            if (out.size() > p_.maxTokens) {
                Add("CODE_TOO_LONG", Severity::Policy, "more than " + std::to_string(p_.maxTokens) + " tokens");
                return false;
            }
            unsigned char c = static_cast<unsigned char>(s_[i_]);
            if (c == '\n') { ++line_; ++i_; continue; }
            if (c == ' ' || c == '\t' || c == '\r' || c == '\v' || c == '\f') { ++i_; continue; }
            if (c == '-' && Peek(1) == '-') {
                i_ += 2;
                int level;
                if (LongOpen(level)) {
                    std::string ignored;
                    if (!LongBody(level, ignored)) return false;
                } else {
                    while (i_ < s_.size() && s_[i_] != '\n') ++i_;
                }
                continue;
            }
            if (c == '[') {
                size_t save = i_;
                int level;
                if (LongOpen(level)) {
                    Tok t{TK::String, "", line_};
                    if (!LongBody(level, t.text)) return false;
                    out.push_back(std::move(t));
                    continue;
                }
                i_ = save;
            }
            if (c == '"' || c == '\'') {
                Tok t{TK::String, "", line_};
                if (!Quoted(static_cast<char>(c), t.text)) return false;
                out.push_back(std::move(t));
                continue;
            }
            if (IsAlpha(c)) {
                size_t b = i_;
                while (i_ < s_.size() && IsAlnum(static_cast<unsigned char>(s_[i_]))) ++i_;
                std::string w = s_.substr(b, i_ - b);
                TK k = Keywords().count(w) ? TK::Keyword : TK::Name;
                out.push_back(Tok{k, std::move(w), line_});
                continue;
            }
            if (IsDigit(c) || (c == '.' && IsDigit(static_cast<unsigned char>(Peek(1))))) {
                size_t b = i_;
                while (i_ < s_.size()) {
                    char d = s_[i_];
                    if (IsAlnum(static_cast<unsigned char>(d)) || d == '.') {
                        ++i_;
                    } else if ((d == '+' || d == '-') && i_ > b &&
                               (s_[i_ - 1] == 'e' || s_[i_ - 1] == 'E' || s_[i_ - 1] == 'p' || s_[i_ - 1] == 'P')) {
                        ++i_;
                    } else {
                        break;
                    }
                }
                out.push_back(Tok{TK::Number, s_.substr(b, i_ - b), line_});
                continue;
            }
            static const char* ops3[] = {"...", "..=", nullptr};
            static const char* ops2[] = {"..", "==", "~=", "<=", ">=", "::", "//", "<<", ">>", "+=", "-=",
                                         "*=", "/=", "%=", "^=", nullptr};
            bool matched = false;
            for (const char** o = ops3; *o && !matched; ++o) matched = Op(*o, 3, out);
            for (const char** o = ops2; *o && !matched; ++o) matched = Op(*o, 2, out);
            if (matched) continue;
            if (std::string("+-*/%^#&~|<>=(){}[];:,.").find(static_cast<char>(c)) != std::string::npos) {
                out.push_back(Tok{TK::Op, std::string(1, static_cast<char>(c)), line_});
                ++i_;
                continue;
            }
            Add("CODE_SYNTAX", Severity::Format, "unexpected character outside strings and comments");
            return false;
        }
        return true;
    }

private:
    static bool IsAlpha(unsigned char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'; }
    static bool IsDigit(unsigned char c) { return c >= '0' && c <= '9'; }
    static bool IsAlnum(unsigned char c) { return IsAlpha(c) || IsDigit(c); }
    char Peek(size_t k) const { return i_ + k < s_.size() ? s_[i_ + k] : '\0'; }

    void Add(const std::string& code, Severity sev, const std::string& detail) {
        r_.Add(code, sev, "line " + std::to_string(line_) + ": " + detail, where_);
    }

    bool Op(const char* op, size_t n, std::vector<Tok>& out) {
        if (s_.compare(i_, n, op) != 0) return false;
        out.push_back(Tok{TK::Op, op, line_});
        i_ += n;
        return true;
    }

    // At '[': reads "[" "="* "[" and returns its level. Leaves i_ after it; false (i_ unchanged) if not one.
    bool LongOpen(int& level) {
        if (Peek(0) != '[') return false;
        size_t k = 1;
        while (Peek(k) == '=') ++k;
        if (Peek(k) != '[') return false;
        level = static_cast<int>(k - 1);
        i_ += k + 1;
        return true;
    }

    bool LongBody(int level, std::string& body) {
        if (static_cast<uint64_t>(level) > p_.maxLongBracketLevel) {
            Add("CODE_LONG_BRACKET", Severity::Policy, "long bracket level " + std::to_string(level) + " is too deep");
            return false;
        }
        std::string close = "]" + std::string(static_cast<size_t>(level), '=') + "]";
        size_t e = s_.find(close, i_);
        if (e == std::string::npos) {
            Add("CODE_SYNTAX", Severity::Format, "unfinished long string or comment");
            return false;
        }
        body = s_.substr(i_, e - i_);
        if (!body.empty() && body[0] == '\r') body.erase(0, 1);
        if (!body.empty() && body[0] == '\n') body.erase(0, 1);
        line_ += static_cast<int>(std::count(s_.begin() + static_cast<std::ptrdiff_t>(i_),
                                             s_.begin() + static_cast<std::ptrdiff_t>(e), '\n'));
        i_ = e + close.size();
        return true;
    }

    static int HexDigit(char c) {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    }

    bool Quoted(char q, std::string& out) {
        ++i_;
        while (i_ < s_.size()) {
            char c = s_[i_];
            if (c == q) { ++i_; return true; }
            if (c == '\n') break;
            if (c != '\\') { out.push_back(c); ++i_; continue; }
            ++i_;
            if (i_ >= s_.size()) break;
            char e = s_[i_];
            switch (e) {
                case 'a': out.push_back('\a'); ++i_; break;
                case 'b': out.push_back('\b'); ++i_; break;
                case 'f': out.push_back('\f'); ++i_; break;
                case 'n': out.push_back('\n'); ++i_; break;
                case 'r': out.push_back('\r'); ++i_; break;
                case 't': out.push_back('\t'); ++i_; break;
                case 'v': out.push_back('\v'); ++i_; break;
                case '\n': out.push_back('\n'); ++line_; ++i_; break;
                case 'x':
                case 'z':
                case 'u':
                    // Lua 5.2+/Luau escapes. WoW runs Lua 5.1, which reads "\x41" as "x41": the scanner and the
                    // game would disagree about the string, so these are refused instead of decoded.
                    Add("CODE_SYNTAX", Severity::Format, std::string("the escape \\") + e + " is not Lua 5.1");
                    return false;
                default:
                    if (e >= '0' && e <= '9') {   // \ddd, up to three decimal digits
                        int v = 0, n = 0;
                        while (n < 3 && i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') {
                            v = v * 10 + (s_[i_] - '0');
                            ++i_;
                            ++n;
                        }
                        if (v > 255) { Add("CODE_SYNTAX", Severity::Format, "decimal escape too large"); return false; }
                        out.push_back(static_cast<char>(v));
                    } else {
                        out.push_back(e);   // \\ \" \' and Lua 5.1's "any other character is itself"
                        ++i_;
                    }
            }
        }
        Add("CODE_SYNTAX", Severity::Format, "unfinished string");
        return false;
    }

    const std::string& s_;
    const CodePolicy& p_;
    Report& r_;
    std::string where_;
    size_t i_ = 0;
    int line_ = 1;
};

bool IsOp(const Tok* t, const char* op) { return t && t->kind == TK::Op && t->text == op; }
bool IsKw(const Tok* t, const char* kw) { return t && t->kind == TK::Keyword && t->text == kw; }

}  // namespace

void ScanLuaCode(const std::string& code, const CodePolicy& p, Report& r, const std::string& where) {
    auto add = [&](const std::string& c, Severity s, const std::string& d) { r.Add(c, s, d, where); };

    if (!p.allowed) {
        add("CODE_NOT_ALLOWED", Severity::Policy, "custom code is not allowed in uploads");
        return;
    }
    if (code.size() > p.maxBytes) {
        add("CODE_TOO_LONG", Severity::Policy,
            std::to_string(code.size()) + " bytes (most allowed " + std::to_string(p.maxBytes) + ")");
        return;
    }
    // Raw bytes: bytecode and control characters.
    if (code.find('\x1b') != std::string::npos) {
        add("CODE_BYTECODE", Severity::Malicious, "contains ESC (0x1B), the start of Lua bytecode");
        return;
    }
    uint64_t lines = 1, lineLen = 0, longest = 0;
    for (unsigned char c : code) {
        if (c == '\n') {
            ++lines;
            lineLen = 0;
            continue;
        }
        ++lineLen;
        longest = std::max(longest, lineLen);
        if (c < 0x20 && c != '\t' && c != '\r' && c != '\v' && c != '\f') {
            add("CODE_CONTROL_CHAR", Severity::Malicious, "control character in the code");
            return;
        }
    }
    if (lines > p.maxLines) {
        add("CODE_TOO_LONG", Severity::Policy, std::to_string(lines) + " lines (most " + std::to_string(p.maxLines) + ")");
        return;
    }
    if (longest > p.maxLineChars) {
        add("CODE_TOO_LONG", Severity::Policy, "a line has " + std::to_string(longest) + " bytes (most " +
                                                   std::to_string(p.maxLineChars) + ")");
        return;
    }

    std::vector<Tok> toks;
    Lexer lex(code, p, r, where);
    if (!lex.Run(toks)) return;

    // Names declared by the code itself: locals, parameters, loop variables, assignment targets.
    std::set<std::string> declared;
    for (size_t k = 0; k < toks.size(); ++k) {
        const Tok& t = toks[k];
        const Tok* next = k + 1 < toks.size() ? &toks[k + 1] : nullptr;
        const Tok* prev = k > 0 ? &toks[k - 1] : nullptr;
        if (t.kind == TK::Name && IsOp(next, "=")) declared.insert(t.text);
        if (t.kind == TK::Name && IsKw(prev, "function")) declared.insert(t.text);
        if (IsKw(&t, "local") || IsKw(&t, "for")) {
            size_t j = k + 1;
            if (j < toks.size() && IsKw(&toks[j], "function")) ++j;
            while (j < toks.size() && toks[j].kind == TK::Name) {
                declared.insert(toks[j].text);
                if (j + 1 < toks.size() && IsOp(&toks[j + 1], ",")) j += 2;
                else break;
            }
        }
        if (IsKw(&t, "function")) {   // parameters: function [name[.x][:y]] ( a, b, ... )
            size_t j = k + 1;
            while (j < toks.size() && !IsOp(&toks[j], "(") && j < k + 16) ++j;
            for (++j; j < toks.size() && !IsOp(&toks[j], ")"); ++j) {
                if (toks[j].kind == TK::Name) declared.insert(toks[j].text);
            }
        }
    }

    // Walk the tokens.
    std::vector<char> stack;   // ( [ { B (block ... end) R (repeat ... until)
    bool deepReported = false, endless = false, anyBreak = false;
    std::set<std::string> unknown;
    for (size_t k = 0; k < toks.size() && !r.Full(); ++k) {
        const Tok& t = toks[k];
        const Tok* prev = k > 0 ? &toks[k - 1] : nullptr;
        const Tok* next = k + 1 < toks.size() ? &toks[k + 1] : nullptr;
        const std::string at = "line " + std::to_string(t.line) + ": ";

        // Nesting.
        char open = 0, close = 0;
        if (t.kind == TK::Op && (t.text == "(" || t.text == "[" || t.text == "{")) open = t.text[0];
        if (t.kind == TK::Op && t.text == ")") close = '(';
        if (t.kind == TK::Op && t.text == "]") close = '[';
        if (t.kind == TK::Op && t.text == "}") close = '{';
        if (t.kind == TK::Keyword) {
            if (t.text == "function" || t.text == "if" || t.text == "do") open = 'B';
            else if (t.text == "repeat") open = 'R';
            else if (t.text == "end") close = 'B';
            else if (t.text == "until") close = 'R';
            else if (t.text == "break") anyBreak = true;
        }
        if (open) {
            stack.push_back(open);
            if (stack.size() > p.maxNesting && !deepReported) {
                add("CODE_TOO_DEEP", Severity::Policy, at + "nested deeper than " + std::to_string(p.maxNesting));
                deepReported = true;
                return;
            }
        }
        if (close) {
            if (stack.empty() || stack.back() != close) {
                add("CODE_SYNTAX", Severity::Format, at + "'" + t.text + "' does not match what it closes");
                return;
            }
            stack.pop_back();
        }

        // Endless loops: while true do / while 1 do / until false / until nil.
        if (IsKw(&t, "while") && next && (IsKw(next, "true") || (next->kind == TK::Number && next->text == "1"))) {
            if (k + 2 < toks.size() && IsKw(&toks[k + 2], "do")) endless = true;
        }
        if (IsKw(&t, "until") && next && (IsKw(next, "false") || IsKw(next, "nil"))) endless = true;

        if (t.kind == TK::Name) {
            bool field = prev && prev->kind == TK::Op && (prev->text == "." || prev->text == ":");
            if (p.deniedNames.count(t.text)) {
                add("CODE_DENIED_NAME", Severity::Malicious, at + "uses '" + Quote(t.text) + "'");
                continue;
            }
            if (field) {
                bool bad = p.deniedFields.count(t.text) > 0;
                for (const std::string& sub : p.deniedFieldSubstrings) {
                    if (t.text.find(sub) != std::string::npos) bad = true;
                }
                if (bad) add("CODE_DENIED_FIELD", Severity::Malicious, at + "uses the method or field '" + Quote(t.text) + "'");
                continue;
            }
            // Table constructor keys ({ name = 1 }) were recorded as "declared" above, which is enough here:
            // the runtime environment only holds the sandbox's names anyway.
            if (!declared.count(t.text) && !p.sandboxGlobals.count(t.text)) unknown.insert(t.text);
            continue;
        }

        if (t.kind == TK::String) {
            const std::string& s = t.text;
            if (s.size() > p.maxStringLiteralBytes) {
                add("CODE_STRING_TOO_LONG", Severity::Policy, at + "a string of " + std::to_string(s.size()) + " bytes");
                continue;
            }
            if (s.find('\x1b') != std::string::npos) {
                add("CODE_BYTECODE", Severity::Malicious, at + "a string holds ESC (Lua bytecode)");
                continue;
            }
            if (s.find('\0') != std::string::npos) {
                add("CODE_CONTROL_CHAR", Severity::Malicious, at + "a string holds a NUL byte");
                continue;
            }
            std::string low = Lower(s);
            bool text = low.rfind("http", 0) == 0;
            for (const std::string& d : p.deniedText) {
                if (!d.empty() && low.find(d) != std::string::npos) text = true;
            }
            if (text) {
                add("CODE_DENIED_TEXT", Severity::Policy, at + "a string holds a web address or file path");
                continue;
            }
            for (size_t i = 0; i + 1 < s.size(); ++i) {
                if (s[i] == '|' && p.deniedStringEscapes.find(s[i + 1]) != std::string::npos) {
                    add("CODE_DENIED_TEXT", Severity::Policy, at + "a string holds a WoW link/texture escape (|" +
                                                                  std::string(1, s[i + 1]) + ")");
                    break;
                }
                if (s[i] == '|' && s[i + 1] == '|') ++i;
            }
            bool namesBlocked = p.deniedNames.count(s) || p.deniedFields.count(s);
            for (const std::string& sub : p.deniedFieldSubstrings) {
                if (!sub.empty() && s.find(sub) != std::string::npos) namesBlocked = true;   // f["Set..Attribute"]
            }
            if (namesBlocked) {
                add("CODE_DENIED_NAME_IN_STRING", Severity::Malicious, at + "the string \"" + Quote(s) + "\" names a blocked function");
            }
        }
    }
    if (!stack.empty()) {
        add("CODE_SYNTAX", Severity::Format, "a block or bracket is never closed");
        return;
    }
    if (p.rejectEndlessLoops && endless && !anyBreak) {
        add("CODE_ENDLESS_LOOP", Severity::Policy, "a 'while true' / 'until false' loop without any 'break' would freeze the game");
    }
    size_t shown = 0;
    for (const std::string& n : unknown) {
        if (++shown > 8) break;
        add("CODE_UNKNOWN_GLOBAL", Severity::Policy, "'" + Quote(n) + "' is not part of the custom code sandbox");
    }
}

}  // namespace sui
