# Install the catalog player and the device diagnostics into the generated app.
import os
import pathlib


def once(text, old, new, label):
    assert text.count(old) == 1, "pattern not found exactly once: " + label
    return text.replace(old, new)


here = pathlib.Path(__file__).resolve().parent
hv = pathlib.Path("src/safari/iOS (App)/HelpView.swift")
s = hv.read_text(encoding="utf-8")

s = once(s, '''                Text("Синхронизация с расширением")
            }
''', '''                Text("Синхронизация с расширением")
            }

            if #available(iOS 16.0, *) {
                DiagnosticChecksSection()
            }
''', "diagnostics checks")
s += "\n" + (here / "BetterMelon.swift").read_text(encoding="utf-8")
swift = (here / "v230-stream.swift").read_text(encoding="utf-8")
s = s.rstrip("\n") + "\n" + swift.replace("@@BUILD@@", os.environ.get("GITHUB_RUN_NUMBER", "локальная"))
hv.write_text(s, encoding="utf-8")
