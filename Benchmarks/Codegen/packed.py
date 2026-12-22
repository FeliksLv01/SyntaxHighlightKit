"""Lower a typed grammar to a compact program and emit its matching Swift reader."""

import zlib


def number(n):
    if not isinstance(n, int) or not 0 <= n < 2**35:
        raise ValueError(n)
    return bytes([(n & 127) | 128]) + number(n >> 7) if n >= 128 else bytes([n])


def string(value):
    data = value.encode("utf8")
    return number(len(data)) + data


def sequence(items):
    parts = list(items)
    return number(len(parts)) + b"".join(parts)


def compile_schema(fields, groups):
    # Each codec pairs a Python encoder with the Swift expression that consumes it.
    codecs = {
        "Int": (number, "number()"),
        "Bool": (number, "number() != 0"),
        "String": (string, "string()"),
        "Double": (lambda x: string(str(x)), "score()"),
        "Action": (string, "value(Action.self)"),
        "Kind": (string, "value(Rule.Kind.self)"),
        "[Int: [String]]": (
            lambda x: sequence(
                number(int(k)) + sequence(map(string, v)) for k, v in x.items()
            ),
            "requirements()",
        ),
        "KeywordSet": (
            lambda x: (
                number(x["pattern"])
                + sequence(
                    string(k) + string(str(s)) + string(words)
                    for k, s, words in groups(x)
                )
            ),
            "keywords()",
        ),
    }
    output = ["extension Program {"]

    def codec(t):
        if t in codecs:
            return codecs[t]
        if t.startswith(("[", "Set<")):
            is_set = t.startswith("Set<")
            encode, expression = codec(t[4:-1] if is_set else t[1:-1])
            swift = "(0 ..< number()).map { _ in try " + expression + " }"
            return (
                lambda values: sequence(map(encode, values)),
                "Set(" + swift + ")" if is_set else swift,
            )
        raise ValueError("Missing codec for " + t)

    def record(name):
        props = fields(name)
        mask = {
            k: 1 << i
            for i, k in enumerate(k for k, t in props.items() if t.endswith("?"))
        }
        parts = []
        method = name.lower()
        output.append(f"    mutating func {method}() throws -> {name} {{")
        if mask:
            output.append("        let mask = try number()")
        args = []
        for k, t in props.items():
            encode, expression = codec(t.rstrip("?"))
            if k in mask:
                if t == "Bool?":
                    expression = "true"
                    encode = None
                expression = f"(mask & {mask[k]}) != 0 ? {expression} : nil"
            parts.append((k, encode))
            args.append(f"            {k}: {expression}")
        output.extend(
            [f"        return try {name}(", ",\n".join(args), "        )", "    }"]
        )

        def write(row):
            if row.keys() - props.keys():
                raise ValueError(name + " has an unknown property")
            data = (
                number(sum(bit for k, bit in mask.items() if k in row)) if mask else b""
            )
            for k, encode in parts:
                if k in mask and k not in row:
                    continue
                if encode is None:
                    if row[k] is not True:
                        raise ValueError("Optional switches must be true or absent")
                else:
                    data += encode(row[k])
            return data

        codecs[name] = (write, method + "()")

    for name in ["Rule", "Scope", "Mode", "Grammar"]:
        record(name)
    output.append("}")

    return codecs["Grammar"][0], output


def compress(data):
    obj = zlib.compressobj(level=9, wbits=-15)
    return obj.compress(data) + obj.flush()
