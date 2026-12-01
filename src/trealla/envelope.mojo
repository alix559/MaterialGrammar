"""Standardized JSON envelope parsing and safe Prolog string escaping."""


@fieldwise_init
struct Envelope(Copyable, Equatable, Movable, Writable):
    """Parsed standardized JSON envelope emitted by `prolog/bridge.pl`.

    Envelope shapes:
    - Success: `{"status":"ok","result":<JSON value>}`
    - Failure: `{"status":"fail"}`
    - Exception: `{"status":"error","error":"<error message>"}`
    """

    var status: String
    var result_json: String
    var error_message: String

    def is_ok(self) -> Bool:
        return self.status == "ok"

    def is_fail(self) -> Bool:
        return self.status == "fail"

    def is_error(self) -> Bool:
        return self.status == "error"


def escape_prolog_string(value: StringSlice) raises -> String:
    """Encode an arbitrary UTF-8 string as a safe Prolog double-quoted literal.

    Prevents Prolog syntax injection regardless of quotes, operators, periods,
    comments, or control characters in `value`. Rejects embedded NUL bytes
    since C FFI strings are NUL-terminated.
    """
    comptime HEX: StaticString = "0123456789abcdef"
    var hex_bytes = HEX.as_bytes()
    var raw = value.as_bytes()

    var out = List[UInt8](capacity=len(raw) + 2)
    out.append(UInt8(ord('"')))

    for b in raw:
        if b == 0:
            raise Error("Prolog FFI input cannot contain embedded NUL bytes")
        elif b == UInt8(ord('"')):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord('"')))
        elif b == UInt8(ord("\\")):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("\\")))
        elif b == UInt8(ord("\n")):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("n")))
        elif b == UInt8(ord("\r")):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("r")))
        elif b == UInt8(ord("\t")):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("t")))
        elif b < 32:
            # Prolog ISO hex escape: \xNN\
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("x")))
            out.append(hex_bytes[Int(b >> 4)])
            out.append(hex_bytes[Int(b & 0x0F)])
            out.append(UInt8(ord("\\")))
        else:
            out.append(b)

    out.append(UInt8(ord('"')))
    return String(unsafe_from_utf8=out)


def _is_ws(b: UInt8) -> Bool:
    return b == 32 or b == 9 or b == 10 or b == 13


def _skip_ws(bytes: Span[UInt8, _], start: Int) -> Int:
    var i = start
    var n = len(bytes)
    while i < n and _is_ws(bytes[i]):
        i += 1
    return i


def _hex_val(b: UInt8) raises -> UInt32:
    if b >= UInt8(ord("0")) and b <= UInt8(ord("9")):
        return UInt32(b - UInt8(ord("0")))
    if b >= UInt8(ord("a")) and b <= UInt8(ord("f")):
        return UInt32(b - UInt8(ord("a")) + 10)
    if b >= UInt8(ord("A")) and b <= UInt8(ord("F")):
        return UInt32(b - UInt8(ord("A")) + 10)
    raise Error("Invalid hex digit in JSON unicode escape")


def _append_utf8_codepoint(mut out: List[UInt8], cp: UInt32) raises:
    if cp <= 0x7F:
        out.append(UInt8(cp))
    elif cp <= 0x7FF:
        out.append(UInt8(0xC0 | (cp >> 6)))
        out.append(UInt8(0x80 | (cp & 0x3F)))
    elif cp <= 0xFFFF:
        out.append(UInt8(0xE0 | (cp >> 12)))
        out.append(UInt8(0x80 | ((cp >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (cp & 0x3F)))
    elif cp <= 0x10FFFF:
        out.append(UInt8(0xF0 | (cp >> 18)))
        out.append(UInt8(0x80 | ((cp >> 12) & 0x3F)))
        out.append(UInt8(0x80 | ((cp >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (cp & 0x3F)))
    else:
        raise Error("Invalid Unicode codepoint in JSON escape")


def _parse_json_string(
    bytes: Span[UInt8, _], start: Int
) raises -> Tuple[String, Int]:
    var n = len(bytes)
    if start >= n or bytes[start] != UInt8(ord('"')):
        raise Error("Expected '\"' at start of JSON string")

    var i = start + 1
    var out = List[UInt8]()

    while i < n:
        var b = bytes[i]
        if b == UInt8(ord('"')):
            return (String(unsafe_from_utf8=out), i + 1)

        if b != UInt8(ord("\\")):
            out.append(b)
            i += 1
            continue

        i += 1
        if i >= n:
            raise Error("Unterminated escape sequence in JSON string")

        var esc = bytes[i]
        i += 1
        if esc == UInt8(ord('"')):
            out.append(UInt8(ord('"')))
        elif esc == UInt8(ord("\\")):
            out.append(UInt8(ord("\\")))
        elif esc == UInt8(ord("/")):
            out.append(UInt8(ord("/")))
        elif esc == UInt8(ord("b")):
            out.append(8)
        elif esc == UInt8(ord("f")):
            out.append(12)
        elif esc == UInt8(ord("n")):
            out.append(UInt8(ord("\n")))
        elif esc == UInt8(ord("r")):
            out.append(UInt8(ord("\r")))
        elif esc == UInt8(ord("t")):
            out.append(UInt8(ord("\t")))
        elif esc == UInt8(ord("u")):
            if i + 4 > n:
                raise Error("Truncated \\uXXXX escape in JSON string")
            var code = (
                (_hex_val(bytes[i]) << 12)
                | (_hex_val(bytes[i + 1]) << 8)
                | (_hex_val(bytes[i + 2]) << 4)
                | _hex_val(bytes[i + 3])
            )
            i += 4
            # Handle UTF-16 surrogate pairs
            if code >= 0xD800 and code <= 0xDBFF:
                if (
                    i + 6 <= n
                    and bytes[i] == UInt8(ord("\\"))
                    and bytes[i + 1] == UInt8(ord("u"))
                ):
                    var low = (
                        (_hex_val(bytes[i + 2]) << 12)
                        | (_hex_val(bytes[i + 3]) << 8)
                        | (_hex_val(bytes[i + 4]) << 4)
                        | _hex_val(bytes[i + 5])
                    )
                    if low >= 0xDC00 and low <= 0xDFFF:
                        i += 6
                        code = (
                            0x10000
                            + ((code - 0xD800) << 10)
                            + (low - 0xDC00)
                        )
            _append_utf8_codepoint(out, code)
        else:
            raise Error("Invalid escape character in JSON string")

    raise Error("Unterminated JSON string")


def _scan_json_value_end(bytes: Span[UInt8, _], start: Int) raises -> Int:
    """Return byte index immediately past one complete JSON value."""
    var n = len(bytes)
    var i = _skip_ws(bytes, start)
    if i >= n:
        raise Error("Unexpected end of JSON input")

    var first = bytes[i]
    if first == UInt8(ord('"')):
        var _, next_i = _parse_json_string(bytes, i)
        return next_i

    if first == UInt8(ord("{")) or first == UInt8(ord("[")):
        var depth = 0
        while i < n:
            var c = bytes[i]
            if c == UInt8(ord('"')):
                var _, after_str = _parse_json_string(bytes, i)
                i = after_str
                continue
            if c == UInt8(ord("{")) or c == UInt8(ord("[")):
                depth += 1
            elif c == UInt8(ord("}")) or c == UInt8(ord("]")):
                depth -= 1
                if depth == 0:
                    return i + 1
                if depth < 0:
                    raise Error("Mismatched closing bracket in JSON")
            i += 1
        raise Error("Unterminated JSON container")

    # Primitive literal: number, true, false, null
    while i < n:
        var c = bytes[i]
        if (
            _is_ws(c)
            or c == UInt8(ord(","))
            or c == UInt8(ord("}"))
            or c == UInt8(ord("]"))
        ):
            break
        i += 1
    return i


def _slice_to_string(bytes: Span[UInt8, _], start: Int, end: Int) -> String:
    var sub = List[UInt8](capacity=end - start)
    for idx in range(start, end):
        sub.append(bytes[idx])
    return String(unsafe_from_utf8=sub)


def parse_envelope(raw_json: StringSlice) raises -> Envelope:
    """Parse a standardized JSON envelope produced by `prolog/bridge.pl`."""
    var bytes = raw_json.as_bytes()
    var n = len(bytes)
    var i = _skip_ws(bytes, 0)
    if i >= n or bytes[i] != UInt8(ord("{")):
        raise Error(t"Invalid bridge JSON envelope: {raw_json}")
    i += 1

    var status = String("")
    var result_json = String("")
    var error_message = String("")

    i = _skip_ws(bytes, i)
    if i < n and bytes[i] == UInt8(ord("}")):
        raise Error("Empty bridge JSON envelope")

    while i < n:
        i = _skip_ws(bytes, i)
        var key, after_key = _parse_json_string(bytes, i)
        i = _skip_ws(bytes, after_key)
        if i >= n or bytes[i] != UInt8(ord(":")):
            raise Error("Expected ':' in bridge JSON envelope")
        i = _skip_ws(bytes, i + 1)

        if key == "status":
            var val, after_val = _parse_json_string(bytes, i)
            status = val
            i = after_val
        elif key == "error":
            var val, after_val = _parse_json_string(bytes, i)
            error_message = val
            i = after_val
        elif key == "result":
            var val_end = _scan_json_value_end(bytes, i)
            result_json = _slice_to_string(bytes, i, val_end)
            i = val_end
        else:
            i = _scan_json_value_end(bytes, i)

        i = _skip_ws(bytes, i)
        if i < n and bytes[i] == UInt8(ord(",")):
            i += 1
            continue
        if i < n and bytes[i] == UInt8(ord("}")):
            i += 1
            break
        raise Error(t"Malformed bridge JSON envelope: {raw_json}")

    if not status:
        raise Error(t"Bridge JSON envelope missing 'status': {raw_json}")

    return Envelope(
        status=status^,
        result_json=result_json^,
        error_message=error_message^,
    )
