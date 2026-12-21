#pragma once

#include <cctype>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <iomanip>
#include <map>
#include <sstream>
#include <string>
#include <variant>
#include <vector>

namespace openroom::json {

struct Value;
using Object = std::map<std::string, Value>;
using Array = std::vector<Value>;

struct Value {
    using Storage = std::variant<std::nullptr_t, bool, double, std::string, Array, Object>;
    Storage data{nullptr};

    Value() = default;
    Value(std::nullptr_t) : data(nullptr) {}
    Value(bool b) : data(b) {}
    Value(int i) : data(static_cast<double>(i)) {}
    Value(int64_t i) : data(static_cast<double>(i)) {}
    Value(uint32_t i) : data(static_cast<double>(i)) {}
    Value(uint64_t i) : data(static_cast<double>(i)) {}
    Value(float f) : data(static_cast<double>(f)) {}
    Value(double d) : data(d) {}
    Value(const char* s) : data(std::string(s ? s : "")) {}
    Value(std::string s) : data(std::move(s)) {}
    Value(Array a) : data(std::move(a)) {}
    Value(Object o) : data(std::move(o)) {}

    bool isNull() const { return std::holds_alternative<std::nullptr_t>(data); }
    bool isBool() const { return std::holds_alternative<bool>(data); }
    bool isNumber() const { return std::holds_alternative<double>(data); }
    bool isString() const { return std::holds_alternative<std::string>(data); }
    bool isArray() const { return std::holds_alternative<Array>(data); }
    bool isObject() const { return std::holds_alternative<Object>(data); }

    bool asBool(bool def = false) const {
        if (auto* v = std::get_if<bool>(&data)) return *v;
        if (auto* n = std::get_if<double>(&data)) return *n != 0.0;
        return def;
    }

    double asNumber(double def = 0.0) const {
        if (auto* v = std::get_if<double>(&data)) return std::isfinite(*v) ? *v : def;
        if (auto* b = std::get_if<bool>(&data)) return *b ? 1.0 : 0.0;
        return def;
    }

    int asInt(int def = 0) const { return static_cast<int>(std::llround(asNumber(static_cast<double>(def)))); }
    float asFloat(float def = 0.0f) const { return static_cast<float>(asNumber(static_cast<double>(def))); }

    const std::string& asString() const {
        static const std::string empty;
        if (auto* v = std::get_if<std::string>(&data)) return *v;
        return empty;
    }

    std::string asStringOr(const std::string& def) const {
        if (auto* v = std::get_if<std::string>(&data)) return *v;
        return def;
    }

    const Array& asArray() const {
        static const Array empty;
        if (auto* v = std::get_if<Array>(&data)) return *v;
        return empty;
    }

    const Object& asObject() const {
        static const Object empty;
        if (auto* v = std::get_if<Object>(&data)) return *v;
        return empty;
    }

    const Value* get(const std::string& key) const {
        auto* o = std::get_if<Object>(&data);
        if (!o) return nullptr;
        auto it = o->find(key);
        return it == o->end() ? nullptr : &it->second;
    }

    bool getBool(const std::string& key, bool def = false) const {
        const auto* v = get(key);
        return v ? v->asBool(def) : def;
    }

    double getNumber(const std::string& key, double def = 0.0) const {
        const auto* v = get(key);
        return v ? v->asNumber(def) : def;
    }

    int getInt(const std::string& key, int def = 0) const {
        const auto* v = get(key);
        return v ? v->asInt(def) : def;
    }

    float getFloat(const std::string& key, float def = 0.0f) const {
        const auto* v = get(key);
        return v ? v->asFloat(def) : def;
    }

    std::string getString(const std::string& key, const std::string& def = "") const {
        const auto* v = get(key);
        return v ? v->asStringOr(def) : def;
    }
};

inline void escapeString(const std::string& s, std::string& out) {
    out.push_back('"');
    for (unsigned char c : s) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b"; break;
            case '\f': out += "\\f"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(c));
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
        }
    }
    out.push_back('"');
}

inline void stringifyInto(const Value& v, std::string& out) {
    if (v.isNull()) {
        out += "null";
    } else if (v.isBool()) {
        out += v.asBool() ? "true" : "false";
    } else if (v.isNumber()) {
        const double d = v.asNumber(0.0);
        if (!std::isfinite(d)) {
            out += "0";
        } else if (std::floor(d) == d && std::fabs(d) < 9007199254740992.0) {
            out += std::to_string(static_cast<int64_t>(d));
        } else {
            char buf[64];
            std::snprintf(buf, sizeof(buf), "%.6g", d);
            out += buf;
        }
    } else if (v.isString()) {
        escapeString(v.asString(), out);
    } else if (v.isArray()) {
        out.push_back('[');
        const auto& arr = v.asArray();
        for (size_t i = 0; i < arr.size(); ++i) {
            if (i > 0) out.push_back(',');
            stringifyInto(arr[i], out);
        }
        out.push_back(']');
    } else if (v.isObject()) {
        out.push_back('{');
        const auto& obj = v.asObject();
        bool first = true;
        for (const auto& [k, val] : obj) {
            if (!first) out.push_back(',');
            first = false;
            escapeString(k, out);
            out.push_back(':');
            stringifyInto(val, out);
        }
        out.push_back('}');
    }
}

inline std::string stringify(const Value& v) {
    std::string out;
    out.reserve(256);
    stringifyInto(v, out);
    return out;
}

class Parser {
public:
    explicit Parser(const std::string& src) : s_(src) {}

    bool parse(Value& out) {
        skipWs();
        if (!parseValue(out, 0)) return false;
        skipWs();
        return pos_ == s_.size();
    }

private:
    const std::string& s_;
    size_t pos_ = 0;

    void skipWs() {
        while (pos_ < s_.size() && (s_[pos_] == ' ' || s_[pos_] == '\t' || s_[pos_] == '\r' || s_[pos_] == '\n')) {
            ++pos_;
        }
    }

    bool parseValue(Value& out, int depth) {
        if (depth > 64 || pos_ >= s_.size()) return false;
        skipWs();
        if (pos_ >= s_.size()) return false;
        const char c = s_[pos_];
        if (c == '{') return parseObject(out, depth + 1);
        if (c == '[') return parseArray(out, depth + 1);
        if (c == '"') {
            std::string str;
            if (!parseString(str)) return false;
            out = Value(std::move(str));
            return true;
        }
        if (c == 't' && s_.compare(pos_, 4, "true") == 0) {
            pos_ += 4;
            out = Value(true);
            return true;
        }
        if (c == 'f' && s_.compare(pos_, 5, "false") == 0) {
            pos_ += 5;
            out = Value(false);
            return true;
        }
        if (c == 'n' && s_.compare(pos_, 4, "null") == 0) {
            pos_ += 4;
            out = Value(nullptr);
            return true;
        }
        if (c == '-' || std::isdigit(static_cast<unsigned char>(c))) {
            return parseNumber(out);
        }
        return false;
    }

    bool parseString(std::string& out) {
        if (pos_ >= s_.size() || s_[pos_] != '"') return false;
        ++pos_;
        out.clear();
        while (pos_ < s_.size()) {
            const char c = s_[pos_++];
            if (c == '"') return true;
            if (c == '\\') {
                if (pos_ >= s_.size()) return false;
                const char esc = s_[pos_++];
                switch (esc) {
                    case '"': out.push_back('"'); break;
                    case '\\': out.push_back('\\'); break;
                    case '/': out.push_back('/'); break;
                    case 'b': out.push_back('\b'); break;
                    case 'f': out.push_back('\f'); break;
                    case 'n': out.push_back('\n'); break;
                    case 'r': out.push_back('\r'); break;
                    case 't': out.push_back('\t'); break;
                    case 'u': {
                        if (pos_ + 4 > s_.size()) return false;
                        unsigned int code = 0;
                        for (int i = 0; i < 4; ++i) {
                            const char h = s_[pos_++];
                            code <<= 4;
                            if (h >= '0' && h <= '9') code |= static_cast<unsigned>(h - '0');
                            else if (h >= 'a' && h <= 'f') code |= static_cast<unsigned>(h - 'a' + 10);
                            else if (h >= 'A' && h <= 'F') code |= static_cast<unsigned>(h - 'A' + 10);
                            else return false;
                        }
                        if (code < 0x80) {
                            out.push_back(static_cast<char>(code));
                        } else if (code < 0x800) {
                            out.push_back(static_cast<char>(0xC0 | (code >> 6)));
                            out.push_back(static_cast<char>(0x80 | (code & 0x3F)));
                        } else {
                            out.push_back(static_cast<char>(0xE0 | (code >> 12)));
                            out.push_back(static_cast<char>(0x80 | ((code >> 6) & 0x3F)));
                            out.push_back(static_cast<char>(0x80 | (code & 0x3F)));
                        }
                        break;
                    }
                    default:
                        return false;
                }
            } else {
                out.push_back(c);
            }
        }
        return false;
    }

    bool parseNumber(Value& out) {
        const char* start = s_.c_str() + pos_;
        char* end = nullptr;
        const double val = std::strtod(start, &end);
        if (end == start) return false;
        pos_ = static_cast<size_t>(end - s_.c_str());
        out = Value(val);
        return true;
    }

    bool parseArray(Value& out, int depth) {
        ++pos_; // '['
        Array arr;
        skipWs();
        if (pos_ < s_.size() && s_[pos_] == ']') {
            ++pos_;
            out = Value(std::move(arr));
            return true;
        }
        while (pos_ < s_.size()) {
            Value elem;
            if (!parseValue(elem, depth)) return false;
            arr.push_back(std::move(elem));
            skipWs();
            if (pos_ >= s_.size()) return false;
            if (s_[pos_] == ']') {
                ++pos_;
                out = Value(std::move(arr));
                return true;
            }
            if (s_[pos_] != ',') return false;
            ++pos_;
        }
        return false;
    }

    bool parseObject(Value& out, int depth) {
        ++pos_; // '{'
        Object obj;
        skipWs();
        if (pos_ < s_.size() && s_[pos_] == '}') {
            ++pos_;
            out = Value(std::move(obj));
            return true;
        }
        while (pos_ < s_.size()) {
            skipWs();
            std::string key;
            if (!parseString(key)) return false;
            skipWs();
            if (pos_ >= s_.size() || s_[pos_] != ':') return false;
            ++pos_;
            Value val;
            if (!parseValue(val, depth)) return false;
            obj.insert_or_assign(std::move(key), std::move(val));
            skipWs();
            if (pos_ >= s_.size()) return false;
            if (s_[pos_] == '}') {
                ++pos_;
                out = Value(std::move(obj));
                return true;
            }
            if (s_[pos_] != ',') return false;
            ++pos_;
        }
        return false;
    }
};

inline bool parse(const std::string& src, Value& out) {
    Parser p(src);
    return p.parse(out);
}

} // namespace openroom::json
