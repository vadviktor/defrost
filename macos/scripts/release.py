#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "onepassword-sdk>=0.3.0",
# ]
# ///
"""
Build Defrost for macOS strictly on your local Mac, run unit tests, embed Sentry DSN
and Sparkle public key via the 1Password Python SDK (`onepassword-sdk`), sign the
update archive with Sparkle EdDSA, update appcast.xml, and publish to GitHub Releases.

Usage:
  ./macos/scripts/release.py --version 0.1.1
  ./macos/scripts/release.py --version 0.1.1 --skip-upload
  ./macos/scripts/release.py --version 0.1.1 --codesign-identity "Developer ID Application: ..."
"""

from __future__ import annotations

import argparse
import asyncio
import datetime
import email.utils
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from onepassword import Client, DesktopAuth

SCRIPT_DIR = Path(__file__).resolve().parent
MACOS_DIR = SCRIPT_DIR.parent
PROJECT_YML = MACOS_DIR / "project.yml"
PROJECT_PATH = MACOS_DIR / "Defrost.xcodeproj"
DERIVED_DATA = MACOS_DIR / "DerivedData"
RELEASES_DIR = MACOS_DIR / "releases"

PUBKEY_RE = re.compile(r"^[A-Za-z0-9+/=]{32,64}$")
SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def find_sparkle_bin(binary_name: str) -> Path | None:
    search_roots = [
        DERIVED_DATA,
        Path.home() / "Library" / "Developer" / "Xcode" / "DerivedData",
    ]
    for root in search_roots:
        if not root.exists():
            continue
        for match in root.rglob(binary_name):
            if match.is_file() and str(match).endswith(f"artifacts/sparkle/Sparkle/bin/{binary_name}"):
                return match
    return None


def read_default_version() -> str:
    content = PROJECT_YML.read_text(encoding="utf-8")
    m = re.search(r'^\s*MARKETING_VERSION:\s*"?([^"\s]+)"?', content, re.MULTILINE)
    if not m:
        raise RuntimeError(f"Could not read MARKETING_VERSION from {PROJECT_YML}. Pass --version explicitly.")
    return m.group(1)


def read_keychain_pubkey(gen_keys: Path, account: str) -> str | None:
    res = subprocess.run(
        [str(gen_keys), "--account", account, "-p"],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        return None
    candidate = res.stdout.strip()
    return candidate if PUBKEY_RE.match(candidate) else None


def escape_xcconfig_url(url: str) -> str:
    return url.replace("://", ":/$(empty)/")


class OnePasswordSession:
    def __init__(self, account_name: str, vault: str, item: str, use_service_account: bool) -> None:
        self.account_name = account_name
        self.vault = vault
        self.item = item
        self.use_service_account = use_service_account
        self._client: Client | None = None
        self._fields_cache: dict[str, str] | None = None

    async def _ensure_fields(self) -> dict[str, str]:
        if self._fields_cache is not None:
            return self._fields_cache

        if self.use_service_account:
            token = os.environ.get("OP_SERVICE_ACCOUNT_TOKEN", "").strip()
            if not token:
                raise RuntimeError("--use-service-account requires OP_SERVICE_ACCOUNT_TOKEN to be set.")
            auth: str | DesktopAuth = token
        else:
            auth = DesktopAuth(account_name=self.account_name)

        self._client = await Client.authenticate(
            auth=auth,
            integration_name="Defrost macOS Local Release",
            integration_version="v0.1.0",
        )
        vaults = await self._client.vaults.list()
        vault_obj = next((v for v in vaults if v.title == self.vault or v.id == self.vault), None)
        if vault_obj is None:
            raise RuntimeError(f"1Password vault '{self.vault}' not found in account '{self.account_name}'.")

        overviews = await self._client.items.list(vault_obj.id)
        item_overview = next((i for i in overviews if i.title == self.item), None)
        if item_overview is None:
            raise RuntimeError(f"1Password item '{self.vault}/{self.item}' not found.")

        item = await self._client.items.get(vault_obj.id, item_overview.id)
        self._fields_cache = {f.title: f.value for f in item.fields if f.title and f.value}
        return self._fields_cache

    async def get_field(self, label: str) -> str | None:
        fields = await self._ensure_fields()
        val = fields.get(label)
        return val.strip() if val else None


def build_appcast_xml(
    appcast_path: Path,
    prev_appcast_path: Path,
    version: str,
    build_num: str,
    download_url: str,
    zip_size: int,
    ed_signature: str,
    repo_slug: str,
    notes: str,
) -> None:
    ET.register_namespace("sparkle", SPARKLE_NS)

    existing_items: list[ET.Element] = []
    if prev_appcast_path.exists():
        try:
            prev_tree = ET.parse(prev_appcast_path)
            prev_channel = prev_tree.getroot().find("channel")
            if prev_channel is not None:
                for item in prev_channel.findall("item"):
                    sv = item.find(f"{{{SPARKLE_NS}}}shortVersionString")
                    encl = item.find("enclosure")
                    item_ver = (
                        sv.text
                        if sv is not None
                        else (encl.attrib.get(f"{{{SPARKLE_NS}}}shortVersionString") if encl is not None else "")
                    )
                    if item_ver != version:
                        existing_items.append(item)
        except Exception:
            pass

    rss = ET.Element(
        "rss",
        {
            "version": "2.0",
            "xmlns:dc": "http://purl.org/dc/elements/1.1/",
        },
    )
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Defrost macOS Updates"
    ET.SubElement(channel, "link").text = f"https://github.com/{repo_slug}/releases"
    ET.SubElement(channel, "description").text = "Signed local Sparkle updates for Defrost on macOS."
    ET.SubElement(channel, "language").text = "en"

    new_item = ET.SubElement(channel, "item")
    ET.SubElement(new_item, "title").text = f"Defrost v{version}"
    ET.SubElement(new_item, "pubDate").text = email.utils.format_datetime(datetime.datetime.now(datetime.timezone.utc))
    ET.SubElement(new_item, f"{{{SPARKLE_NS}}}version").text = build_num
    ET.SubElement(new_item, f"{{{SPARKLE_NS}}}shortVersionString").text = version
    ET.SubElement(new_item, f"{{{SPARKLE_NS}}}minimumSystemVersion").text = "14.0"

    if notes.strip():
        ET.SubElement(new_item, "description").text = notes.strip()
    else:
        ET.SubElement(new_item, f"{{{SPARKLE_NS}}}releaseNotesLink").text = (
            f"https://github.com/{repo_slug}/releases/tag/v{version}"
        )

    enclosure_attrs = {
        "url": download_url,
        "length": str(zip_size),
        "type": "application/octet-stream",
    }
    if ed_signature:
        enclosure_attrs[f"{{{SPARKLE_NS}}}edSignature"] = ed_signature
    ET.SubElement(new_item, "enclosure", enclosure_attrs)

    for old_item in existing_items[:15]:
        channel.append(old_item)

    ET.indent(rss, space="  ")
    ET.ElementTree(rss).write(appcast_path, encoding="utf-8", xml_declaration=True)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Locally build, test, Sparkle-sign, and publish Defrost for macOS to GitHub Releases."
    )
    parser.add_argument("--version", default="", help="Marketing version (default: MARKETING_VERSION in macos/project.yml)")
    parser.add_argument("--build", default="", help="Numeric CFBundleVersion for Sparkle (default: UTC YYYYMMDDHHMM)")
    parser.add_argument("--repo", default="vadviktor/defrost", help="GitHub repository slug (default: vadviktor/defrost)")
    parser.add_argument("--appcast-tag", default="macos-appcast", help="Rolling GitHub release tag hosting appcast.xml")
    parser.add_argument("--sparkle-account", default="defrost", help="Sparkle Keychain account name (default: defrost)")
    parser.add_argument(
        "--op-account",
        default=os.environ.get("OP_ACCOUNT", "my.1password.com"),
        help="1Password account name/URL for DesktopAuth (default: $OP_ACCOUNT or my.1password.com)",
    )
    parser.add_argument("--op-vault", default="Projects", help="1Password vault name (default: Projects)")
    parser.add_argument("--op-item", default="Defrost", help="1Password item title (default: Defrost)")
    parser.add_argument("--use-service-account", action="store_true", help="Use OP_SERVICE_ACCOUNT_TOKEN instead of DesktopAuth")
    parser.add_argument("--release-notes", default="", help="Optional path to release notes file")
    parser.add_argument("--codesign-identity", default=os.environ.get("CODESIGN_IDENTITY", ""), help="Optional Developer ID Application identity")
    parser.add_argument("--notary-profile", default=os.environ.get("NOTARYTOOL_PROFILE", ""), help="Optional xcrun notarytool keychain profile")
    parser.add_argument("--skip-tests", action="store_true", help="Skip DefrostCoreTests before building")
    parser.add_argument("--skip-sentry", action="store_true", help="Build without embedding Sentry DSN")
    parser.add_argument("--skip-upload", action="store_true", help="Build, sign, and package locally without uploading to GitHub")
    parser.add_argument("--allow-unsigned-sparkle", action="store_true", help="Allow --skip-upload dry-run without Sparkle key")
    parser.add_argument("--draft", action="store_true", help="Create GitHub Release as draft")
    parser.add_argument("--prerelease", action="store_true", help="Mark GitHub Release as prerelease")
    return parser.parse_args()


async def run() -> int:
    args = parse_args()
    version = args.version.strip() or read_default_version()
    build_number = args.build.strip() or datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M")
    feed_url = f"https://github.com/{args.repo}/releases/download/{args.appcast_tag}/appcast.xml"

    print(f"=== Defrost macOS Local Release (v{version} build {build_number}) ===")
    print(f"    Repository:  https://github.com/{args.repo}")
    print(f"    Sparkle URL: {feed_url}")

    # 1. Ensure Xcode project is up to date
    pbxproj = PROJECT_PATH / "project.pbxproj"
    if not pbxproj.exists() or PROJECT_YML.stat().st_mtime > pbxproj.stat().st_mtime:
        print("[1/7] Generating Defrost.xcodeproj with XcodeGen...")
        subprocess.run(["xcodegen", "generate"], cwd=MACOS_DIR, check=True)
    else:
        print("[1/7] Defrost.xcodeproj is up to date.")

    # 2. Locate Sparkle CLI tools
    gen_keys = find_sparkle_bin("generate_keys")
    sign_update = find_sparkle_bin("sign_update")
    if gen_keys is None or sign_update is None:
        print("[2/7] Resolving Swift Package dependencies...")
        subprocess.run(
            [
                "xcodebuild",
                "-resolvePackageDependencies",
                "-project",
                str(PROJECT_PATH),
                "-scheme",
                "Defrost",
                "-derivedDataPath",
                str(DERIVED_DATA),
            ],
            check=True,
        )
        gen_keys = find_sparkle_bin("generate_keys")
        sign_update = find_sparkle_bin("sign_update")
    else:
        print("[2/7] Sparkle CLI tools found.")

    op_session = OnePasswordSession(
        account_name=args.op_account,
        vault=args.op_vault,
        item=args.op_item,
        use_service_account=args.use_service_account,
    )

    # Resolve Sparkle public key: env -> Keychain (defrost) -> Keychain (ed25519) -> 1Password SDK
    sparkle_account = args.sparkle_account
    sparkle_pubkey = os.environ.get("SPARKLE_PUBLIC_ED_KEY", "").strip()
    sparkle_source = "env" if sparkle_pubkey else ""

    if not sparkle_pubkey and gen_keys is not None:
        if kc_key := read_keychain_pubkey(gen_keys, sparkle_account):
            sparkle_pubkey = kc_key
            sparkle_source = f"keychain:{sparkle_account}"
        elif sparkle_account != "ed25519" and (kc_key := read_keychain_pubkey(gen_keys, "ed25519")):
            sparkle_account = "ed25519"
            sparkle_pubkey = kc_key
            sparkle_source = "keychain:ed25519"

    if not sparkle_pubkey:
        try:
            op_pub = await op_session.get_field("SPARKLE PUBLIC KEY")
            if op_pub and PUBKEY_RE.match(op_pub):
                sparkle_pubkey = op_pub
                sparkle_source = "1password"
                print(f"    Resolved Sparkle public key from 1Password ({args.op_vault}/{args.op_item}).")
        except Exception as exc:
            if not (args.allow_unsigned_sparkle and args.skip_upload):
                print(f"    Note: 1Password lookup skipped/failed: {exc}")

    if not sparkle_pubkey:
        if args.allow_unsigned_sparkle and args.skip_upload:
            print("    WARNING: No Sparkle EdDSA key found; continuing unsigned dry-run (--allow-unsigned-sparkle).")
        else:
            raise RuntimeError(
                "No Sparkle EdDSA key found in macOS Keychain or 1Password. "
                "Run ./macos/scripts/setup_sparkle_keys.py first."
            )

    # 3. Run unit tests
    if not args.skip_tests:
        print("[3/7] Running DefrostCoreTests...")
        subprocess.run(
            [
                "xcodebuild",
                "test",
                "-project",
                str(PROJECT_PATH),
                "-scheme",
                "Defrost",
                "-destination",
                "platform=macOS",
                "-derivedDataPath",
                str(DERIVED_DATA),
                "-skipPackagePluginValidation",
                "-only-testing:DefrostCoreTests",
            ],
            check=True,
        )
    else:
        print("[3/7] Skipping unit tests (--skip-tests).")

    # 4. Resolve Sentry DSN locally (env or 1Password SDK) and write ephemeral chmod 600 xcconfig
    sentry_dsn = ""
    if not args.skip_sentry:
        env_dsn = os.environ.get("SENTRY_DSN", "").strip()
        if env_dsn and not env_dsn.startswith("op://"):
            sentry_dsn = env_dsn
            print("    Using Sentry DSN from SENTRY_DSN environment variable.")
        else:
            try:
                resolved = await op_session.get_field("SENTRY DSN")
                if resolved:
                    sentry_dsn = resolved
                    print(f"    Resolved Sentry DSN via 1Password SDK ({args.op_vault}/{args.op_item}).")
                else:
                    print("    WARNING: 'SENTRY DSN' field not found in 1Password; building without Sentry DSN.")
            except Exception as exc:
                print(f"    WARNING: Could not read Sentry DSN from 1Password ({exc}); building without Sentry DSN.")

    fd, xcconfig_str = tempfile.mkstemp(prefix="defrost-release-", suffix=".xcconfig")
    os.chmod(xcconfig_str, 0o600)
    xcconfig_path = Path(xcconfig_str)
    try:
        lines = [
            "empty =",
            f"MARKETING_VERSION = {version}",
            f"CURRENT_PROJECT_VERSION = {build_number}",
            f"SPARKLE_FEED_URL = {escape_xcconfig_url(feed_url)}",
            f"SPARKLE_PUBLIC_ED_KEY = {sparkle_pubkey}",
            f"SENTRY_DSN = {escape_xcconfig_url(sentry_dsn)}",
        ]
        if args.codesign_identity:
            lines += [
                "CODE_SIGN_STYLE = Manual",
                f"CODE_SIGN_IDENTITY = {args.codesign_identity}",
                "ENABLE_HARDENED_RUNTIME = YES",
            ]
        else:
            lines += [
                "ENABLE_HARDENED_RUNTIME = NO",
            ]
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")

        print("[4/7] Building Release Defrost.app locally...")
        subprocess.run(
            [
                "xcodebuild",
                "build",
                "-project",
                str(PROJECT_PATH),
                "-scheme",
                "Defrost",
                "-configuration",
                "Release",
                "-destination",
                "platform=macOS",
                "-derivedDataPath",
                str(DERIVED_DATA),
                "-skipPackagePluginValidation",
                "-xcconfig",
                str(xcconfig_path),
            ],
            check=True,
        )
    finally:
        xcconfig_path.unlink(missing_ok=True)

    app_path = DERIVED_DATA / "Build" / "Products" / "Release" / "Defrost.app"
    if not app_path.exists():
        raise RuntimeError(f"Built app not found at {app_path}")

    if args.codesign_identity:
        print(f"    Signing Defrost.app with '{args.codesign_identity}'...")
        subprocess.run(
            [
                "codesign",
                "--force",
                "--deep",
                "--options",
                "runtime",
                "--timestamp",
                "--sign",
                args.codesign_identity,
                str(app_path),
            ],
            check=True,
        )
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app_path)], check=True)

    # 5. Package .zip (for Sparkle) and .dmg (for direct drag-to-Applications install)
    print("[5/7] Packaging Sparkle archive (.zip) and installer (.dmg)...")
    if RELEASES_DIR.exists():
        shutil.rmtree(RELEASES_DIR)
    RELEASES_DIR.mkdir(parents=True, exist_ok=True)

    zip_name = f"Defrost-macos-{version}.zip"
    dmg_name = f"Defrost-macos-{version}.dmg"
    zip_path = RELEASES_DIR / zip_name
    dmg_path = RELEASES_DIR / dmg_name

    subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app_path), str(zip_path)], check=True)

    if args.notary_profile:
        print(f"    Submitting {zip_name} for Apple notarization (profile: {args.notary_profile})...")
        subprocess.run(
            ["xcrun", "notarytool", "submit", str(zip_path), "--keychain-profile", args.notary_profile, "--wait"],
            check=True,
        )
        subprocess.run(["xcrun", "stapler", "staple", str(app_path)], check=True)
        zip_path.unlink()
        subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app_path), str(zip_path)], check=True)

    dmg_staging = Path(tempfile.mkdtemp(prefix="defrost-dmg-"))
    try:
        shutil.copytree(app_path, dmg_staging / "Defrost.app", symlinks=True)
        os.symlink("/Applications", dmg_staging / "Applications")
        subprocess.run(
            [
                "hdiutil",
                "create",
                "-volname",
                f"Defrost {version}",
                "-srcfolder",
                str(dmg_staging),
                "-ov",
                "-format",
                "UDZO",
                str(dmg_path),
            ],
            stdout=subprocess.DEVNULL,
            check=True,
        )
    finally:
        shutil.rmtree(dmg_staging, ignore_errors=True)

    # 6. Sign update archive with Sparkle EdDSA and generate appcast.xml
    print("[6/7] Signing update archive with Sparkle EdDSA and generating appcast.xml...")
    zip_size = zip_path.stat().st_size
    ed_signature = ""

    if sparkle_pubkey and sign_update is not None:
        if sparkle_source.startswith("keychain:"):
            sign_res = subprocess.run(
                [str(sign_update), "--account", sparkle_account, str(zip_path)],
                capture_output=True,
                text=True,
                check=True,
            )
        else:
            print(f"    Streaming Sparkle private key from 1Password SDK ({args.op_vault}/{args.op_item}) into sign_update...")
            priv_key = await op_session.get_field("SPARKLE PRIVATE KEY")
            if not priv_key:
                raise RuntimeError(f"'SPARKLE PRIVATE KEY' not found in 1Password ({args.op_vault}/{args.op_item}).")
            sign_res = subprocess.run(
                [str(sign_update), "--ed-key-file", "-", str(zip_path)],
                input=priv_key + "\n",
                capture_output=True,
                text=True,
                check=True,
            )

        sig_match = re.search(r'sparkle:edSignature="([^"]+)"', sign_res.stdout)
        if not sig_match:
            raise RuntimeError(f"Sparkle sign_update did not return sparkle:edSignature. Output: {sign_res.stdout}")
        ed_signature = sig_match.group(1)

    appcast_path = RELEASES_DIR / "appcast.xml"
    prev_appcast = RELEASES_DIR / "appcast.prev.xml"
    if shutil.which("gh"):
        subprocess.run(
            [
                "gh",
                "release",
                "download",
                args.appcast_tag,
                "--repo",
                args.repo,
                "--pattern",
                "appcast.xml",
                "--output",
                str(prev_appcast),
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    notes = Path(args.release_notes).read_text(encoding="utf-8") if args.release_notes and Path(args.release_notes).is_file() else ""
    download_url = f"https://github.com/{args.repo}/releases/download/v{version}/{zip_name}"
    build_appcast_xml(
        appcast_path=appcast_path,
        prev_appcast_path=prev_appcast,
        version=version,
        build_num=build_number,
        download_url=download_url,
        zip_size=zip_size,
        ed_signature=ed_signature,
        repo_slug=args.repo,
        notes=notes,
    )
    prev_appcast.unlink(missing_ok=True)

    print(f"Local release artifacts created in {RELEASES_DIR}:")
    for p in sorted(RELEASES_DIR.iterdir()):
        size_mb = p.stat().st_size / (1024 * 1024)
        print(f"  - {p.name} ({size_mb:.2f} MB)" if size_mb >= 0.1 else f"  - {p.name} ({p.stat().st_size} B)")

    if args.skip_upload:
        print("=== --skip-upload specified; finished local build & Sparkle packaging. ===")
        return 0

    # 7. Upload to GitHub Releases via local `gh` CLI
    if not shutil.which("gh"):
        raise RuntimeError("GitHub CLI ('gh') is not installed. Install with 'brew install gh' and run 'gh auth login'.")

    print(f"[7/7] Publishing macOS release v{version} and updating {args.appcast_tag} on GitHub Releases...")
    tag = f"v{version}"
    exists = subprocess.run(
        ["gh", "release", "view", tag, "--repo", args.repo],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    ).returncode == 0

    if exists:
        print(f"    Release {tag} already exists; uploading macOS assets with --clobber...")
        subprocess.run(
            ["gh", "release", "upload", tag, str(zip_path), str(dmg_path), str(appcast_path), "--repo", args.repo, "--clobber"],
            check=True,
        )
    else:
        cmd = [
            "gh",
            "release",
            "create",
            tag,
            str(zip_path),
            str(dmg_path),
            str(appcast_path),
            "--repo",
            args.repo,
            "--title",
            f"Defrost v{version}",
        ]
        if args.release_notes and Path(args.release_notes).is_file():
            cmd += ["--notes-file", args.release_notes]
        else:
            cmd += ["--generate-notes"]
        if args.draft:
            cmd.append("--draft")
        if args.prerelease:
            cmd.append("--prerelease")
        subprocess.run(cmd, check=True)

    appcast_exists = subprocess.run(
        ["gh", "release", "view", args.appcast_tag, "--repo", args.repo],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    ).returncode == 0

    if appcast_exists:
        subprocess.run(
            ["gh", "release", "upload", args.appcast_tag, str(appcast_path), "--repo", args.repo, "--clobber"],
            check=True,
        )
    else:
        subprocess.run(
            [
                "gh",
                "release",
                "create",
                args.appcast_tag,
                str(appcast_path),
                "--repo",
                args.repo,
                "--title",
                "Defrost macOS Sparkle Appcast",
                "--notes",
                "Rolling Sparkle 2 appcast feed for Defrost on macOS. Automatically updated locally from macos/scripts/release.py.",
                "--prerelease",
            ],
            check=True,
        )

    print(f"=== Released Defrost macOS v{version} (build {build_number}) to https://github.com/{args.repo}/releases/tag/{tag} ===")
    print(f"    Sparkle feed updated at: {feed_url}")
    return 0


def main() -> None:
    try:
        raise SystemExit(asyncio.run(run()))
    except KeyboardInterrupt:
        raise SystemExit(130)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
