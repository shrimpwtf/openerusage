#!/usr/bin/env python3
"""Edits a checkout of an upstream OpenUsage release in place.

    apply.py kimi  <checkout>   adds the Kimi provider
    apply.py brand <checkout>   renames the app to OpenerUsage, as TRADEMARK.md requires of forks

Every edit is anchored on upstream text and fails loudly when its anchor is gone, so a release that moved
the code stops the splice instead of shipping without it. New files never conflict: they are copied in.
"""

import json
import re
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
APP = "OpenerUsage"
UPSTREAM_ID = "com.robinebers.openusage"
BUNDLE_ID = "wtf.shrimp.openerusage"
REPO = "https://github.com/shrimpwtf/openerusage"
CATALOG = "Sources/OpenUsage/Localizable.xcstrings"


class SpliceError(Exception):
    pass


class Checkout:
    def __init__(self, root: Path):
        self.root = root

    def edit(self, path: str, pattern: str, replacement, *, count: int | None = 1):
        """Replaces `pattern` (a multiline regex). `count` is the exact number of matches expected, or
        None for one or more."""
        file = self.root / path
        text, found = re.subn(pattern, replacement, file.read_text(), flags=re.MULTILINE)
        if found == 0 or (count is not None and found != count):
            raise SpliceError(f"{path}: expected {count or 'at least 1'} match(es) of {pattern!r}, found {found}")
        file.write_text(text)

    def before(self, path: str, anchor: str, block: str):
        self.edit(path, anchor, lambda match: block + match[0])

    def after_line(self, path: str, anchor: str, block: str):
        self.edit(path, anchor + r".*\n", lambda match: match[0] + block)

    def copy_tree(self, source: Path):
        for file in sorted(source.rglob("*")):
            if file.is_file():
                target = self.root / file.relative_to(source)
                if target.exists():
                    raise SpliceError(f"{target.relative_to(self.root)} already exists upstream")
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(file, target)

    def add_strings(self, strings: dict[str, str]):
        """Adds English keys with their Simplified Chinese, keeping the catalog's own order and layout."""
        file = self.root / CATALOG
        catalog = json.loads(file.read_text())
        for key, chinese in strings.items():
            catalog["strings"][key] = {"localizations": {"zh-Hans": {"stringUnit": {"state": "translated", "value": chinese}}}}
        catalog["strings"] = dict(sorted(catalog["strings"].items(), key=lambda item: item[0].casefold()))
        file.write_text(json.dumps(catalog, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n")


DESCRIPTORS = """        case .kimi, .kimiCN:
            [
                percent("session", "Session"),
                percent("weekly", "Weekly"),
                percent("monthly", "Monthly")
            ]
"""

PROVIDERS_SECTION = """## Kimi

- For international accounts on kimi.ai. Sign in with a Kimi device code, the sign-in the Kimi CLI uses.
- The card shows the Kimi Code plan, the 5-hour Session, and the Weekly and Monthly limits Kimi reports.
- Kimi reports some windows both as a share used and as request counts; the card shows the more used.
- An account without a Kimi Code plan has no limits, and the card says so.
- API keys aren't supported.

## Kimi (CN)

- For mainland China accounts on kimi.com. Everything else works as [Kimi](#kimi) does.

"""


def kimi(checkout: Checkout):
    account = "Sources/OpenUsage/Models/Account.swift"
    if re.search(r"^\s*case kimi\b", (checkout.root / account).read_text(), re.MULTILINE):
        raise SpliceError("upstream now ships a Kimi provider; retire the splice")
    checkout.copy_tree(HERE / "kimi")

    checkout.after_line(account, r"^    case grok$", '    case kimi\n    case kimiCN = "kimi-cn"\n')
    checkout.after_line(account, r'^        case \.grok: "Grok"', '        case .kimi: "Kimi"\n        case .kimiCN: "Kimi (CN)"\n')
    checkout.after_line(
        account, r'^        case \.grok: \[\.init\(label: "Usage Dashboard"',
        '        case .kimi, .kimiCN: [.init(label: "Usage Dashboard", url: URL(string: "https://www.\\(kimiDomain)/code/console")!)]\n')
    checkout.edit(account, r"^(        case [^\n]*\.grok)(?=[^\n]*: \[\.oauth\]$)", r"\1, .kimi, .kimiCN")

    logins = "Sources/OpenUsage/Services/DeviceProviderLogins.swift"
    checkout.edit(logins, r"^private func deviceAuthorization\(", "func deviceAuthorization(")
    checkout.after_line(logins, r"^        case \.grok: GrokLogin\(\)", "        case .kimi, .kimiCN: KimiLogin(kind: kind)\n")

    checkout.after_line("Sources/OpenUsage/Providers/AccountProviderRuntime.swift",
                        r"^            case \.grok: try await refreshGrok", "            case .kimi, .kimiCN: try await refreshKimi(credential)\n")

    checkout.edit("Sources/OpenUsage/Stores/LayoutStore+MenuBar.swift",
                  r'^(        case [^\n:]*\.muse[^\n:]*)(?=: \["session", "weekly"\]$)', r"\1, .kimi, .kimiCN")

    checkout.before("Sources/OpenUsage/Providers/Provider+Descriptors.swift", r"^        case \.muse:\n", DESCRIPTORS)
    checkout.after_line(
        "Sources/OpenUsage/Development/DemoFactory.swift", r"^        case \.grok: \[",
        '        case .kimi, .kimiCN: ["Andante", "Moderato", "Allegretto"]\n')

    # Upstream's documentation tests require every provider on these pages.
    checkout.after_line("README.md", r"^- \*\*\[Grok\]\(docs/providers\.md#grok\)\*\*",
                        "- **[Kimi](docs/providers.md#kimi)**: session, weekly, monthly for kimi.ai accounts\n"
                        "- **[Kimi (CN)](docs/providers.md#kimi-cn)**: the same for kimi.com accounts\n")
    providers = "docs/providers.md"
    checkout.after_line(providers, r"^\| Grok \| Device code",
                        "| Kimi | Device code (kimi.ai) | Session, Weekly, Monthly |\n"
                        "| Kimi (CN) | Device code (kimi.com) | Session, Weekly, Monthly |\n")
    checkout.after_line(providers, r"^\| Grok \| `openid",
                        "| Kimi | none | The same device sign-in the Kimi CLI uses, on kimi.ai or kimi.com. OpenUsage only reads your plan limits with it. |\n")
    checkout.before(providers, r"^## Muse Code\n", PROVIDERS_SECTION)
    checkout.after_line("docs/cli.md", r"^\| Grok \| `grok` \|",
                        "| Kimi | `kimi` | `session`, `weekly`, `monthly` |\n| Kimi (CN) | `kimi-cn` | `session`, `weekly`, `monthly` |\n")

    checkout.add_strings({
        "Kimi device sign-in was denied.": "Kimi 设备登录被拒绝。",
        "Kimi reports no Kimi Code plan limits for this account.": "Kimi 未报告此账户的任何 Kimi Code 套餐限额。",
    })


STRING_LITERAL = re.compile(r'"(?:[^"\\\n]|\\.)*"')
MULTILINE_LITERAL = re.compile(r'""".*?"""', re.DOTALL)
NAME = re.compile(r"\bOpenUsage\b")


def rename_literals(text: str) -> str:
    """Renames the app inside string literals only; the module and its types keep upstream's name, and so
    does the User-Agent providers see."""
    def rename(match: re.Match[str]) -> str:
        return NAME.sub(APP, match[0])

    return "".join(
        line if "User-Agent" in line else STRING_LITERAL.sub(rename, line)
        for line in MULTILINE_LITERAL.sub(rename, text).splitlines(keepends=True)
    )


def brand(checkout: Checkout):
    root = checkout.root
    for file in sorted((root / "Sources").rglob("*.swift")):
        text = file.read_text()
        renamed = rename_literals(text).replace(UPSTREAM_ID, BUNDLE_ID)
        if renamed != text:
            file.write_text(renamed)

    catalog = root / CATALOG
    catalog.write_text(NAME.sub(APP, catalog.read_text()))

    about = f"Unofficial fork of [OpenUsage]({'https://github.com/robinebers/openusage'}). Source on [GitHub]({REPO})"
    checkout.edit("Sources/OpenUsage/Support/AboutPanel.swift",
                  r"Open source on \[GitHub\]\(https://github\.com/robinebers/openusage\)", about)
    checkout.add_strings({
        about: f"OpenUsage 的非官方分支版本，[原项目](https://github.com/robinebers/openusage)。源代码见 [GitHub]({REPO})",
    })
    checkout.edit("Sources/OpenUsage/Views/PopoverFooter.swift",
                  r"https://github\.com/robinebers/openusage/issues/new/choose", f"{REPO}/issues/new")

    # The one-time 0.7.x migration reads keys from the original app's config folder, which this fork never ran.
    checkout.edit("Sources/OpenUsage/App/OpenUsageApp.swift",
                  r"^ *Task \{ await APIKeyV1Files\.importOnce\(into: container\.accounts\) \}\n", "")

    # Upstream's analytics project must not collect this fork's installs.
    checkout.edit("Sources/OpenUsage/App/OpenUsageApp.swift", r"PostHogTelemetrySink\(\)", "DiscardingTelemetrySink()")

    release = "script/release.sh"
    checkout.edit(release, r'^APP_NAME="OpenUsage"$', f'APP_NAME="OpenUsage"\nPRODUCT_NAME="{APP}"')
    checkout.edit(release, rf'^BUNDLE_ID="{re.escape(UPSTREAM_ID)}"$', f'BUNDLE_ID="{BUNDLE_ID}"')
    checkout.edit(release, r'^DMG_NAME="\$APP_NAME-', 'DMG_NAME="$PRODUCT_NAME-')
    checkout.edit(release, r'^APP_BUNDLE="\$DIST_DIR/\$APP_NAME\.app"$', 'APP_BUNDLE="$DIST_DIR/$PRODUCT_NAME.app"')
    checkout.edit(release, r"<key>(CFBundleName|CFBundleDisplayName)</key><string>\$APP_NAME</string>",
                  r"<key>\1</key><string>$PRODUCT_NAME</string>", count=2)
    checkout.edit(release, r'"\$STAGE/\$APP_NAME\.app"', '"$STAGE/$PRODUCT_NAME.app"')
    checkout.edit(release, r'-volname "\$APP_NAME"', '-volname "$PRODUCT_NAME"')
    # Builds are ad-hoc signed. The hardened runtime's library validation rejects an ad-hoc Sparkle.framework,
    # so the app would exit at launch; the runtime only matters for notarization, which these builds skip.
    checkout.edit(release, r"--options runtime ", "", count=3)

    checkout.edit("script/check_appcast.py", r"/OpenUsage-\{version\}\.dmg", f"/{APP}-{{version}}.dmg")

    # The fork's own icon and mark replace upstream's, which are trademarks; Swift files are new.
    assets = HERE / "brand"
    for file in sorted(assets.rglob("*")):
        if not file.is_file():
            continue
        target = root / file.relative_to(assets)
        replaces = file.suffix != ".swift"
        if target.exists() != replaces:
            raise SpliceError(f"{target.relative_to(root)}: {'missing' if replaces else 'already exists'} upstream")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(file, target)


if __name__ == "__main__":
    steps = {"kimi": kimi, "brand": brand}
    if len(sys.argv) != 3 or sys.argv[1] not in steps:
        sys.exit(__doc__)
    try:
        steps[sys.argv[1]](Checkout(Path(sys.argv[2]).resolve()))
    except (SpliceError, FileNotFoundError) as error:
        sys.exit(f"splice failed ({sys.argv[1]}): {error}")
