"""Run both public fixture suites against the compiled JVM core. No Android or network required."""
import base64
import json
import pathlib
import subprocess
import sys

def main():
    fixtures = pathlib.Path(sys.argv[1])
    classes = sys.argv[2]
    cases = json.loads((fixtures / "contracts/text-tools.v1.json").read_text())["cases"]
    cases += [dict(id=slug, input=text, options={}, outcome="error" if expected is None else "text", expected=expected)
              for slug, text, expected in json.loads((fixtures / "docs/common-vectors.json").read_text())]
    extra = [
        ("word-counter", "Ice ice ICE ☃ ça 123 can’t", "Words: 5\nUnique words: 3"),
        ("character-counter", "🧰\u00a0", "Characters: 3\nWithout spaces: 2\nBytes: 6"),
        ("line-counter", "a\r\n\nzz\n", "Lines: 4\nNon-blank: 2\nBlank: 2\nLongest line: 2 characters (line 3)"),
        ("remove-empty-lines", " a \r\n\uFEFF\r\nb\n", " a \nb"),
        ("base64-decode", "7aCA", "���"),
        ("url-decoder", "%C0%80", None),
        ("base64", "x"*65537, None),
    ]
    cases += [dict(id=slug,input=text,options={},outcome="error" if expected is None else "text",expected=expected)
              for slug,text,expected in extra]
    b64=lambda s:base64.b64encode(s.encode()).decode()
    rows=[f"{c['id']}\t{int(c['options'].get('dataUrl') is True or c['options'].get('mode')=='uri')}\t{b64(c['input'])}" for c in cases]
    expected=[("ERROR" if c["outcome"]=="error" else "OK\t"+b64(c["expected"])) for c in cases]
    actual=subprocess.run(["java","-cp",classes,"dev.yord.toolkit.ContractRunnerKt"],input="\n".join(rows)+"\n",
                          text=True, capture_output=True, check=True).stdout.splitlines()
    assert len(actual)==len(expected), (len(actual),len(expected))
    for i,(got,want) in enumerate(zip(actual,expected)):
        assert got==want, (i,cases[i]["id"],got,want)
    print(f"{len(cases)} Kotlin execution cases passed.")
if __name__ == "__main__":
    main()
