#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "onepassword-sdk>=0.3.0",
# ]
# ///
"""
Manage Defrost's Sparkle EdDSA signing keys locally on macOS with encrypted
backup & restore via the official 1Password Python SDK (`onepassword-sdk`).

Default 1Password target (matches existing SENTRY DSN convention):
  Account: my.1password.com (via 1Password Desktop App / DesktopAuth)
  Vault:   Projects
  Item:    Defrost
  Fields:  SPARKLE PUBLIC KEY (TEXT), SPARKLE PRIVATE KEY (CONCEALED)

Usage:
  ./macos/scripts/setup_sparkle_keys.py
  ./macos/scripts/setup_sparkle_keys.py --restore-from-1password
  ./macos/scripts/setup_sparkle_keys.py --skip-1password
"""

from __future__ import annotations

import argparse
import asyncio
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from onepassword import (
    Client,
    DesktopAuth,
    ItemCategory,
    ItemCreateParams,
    ItemField,
    ItemFieldType,
    ItemSection,
)

SCRIPT_DIR = Path(__file__).resolve().parent
MACOS_DIR = SCRIPT_DIR.parent
DERIVED_DATA = MACOS_DIR / "DerivedData"
PROJECT_PATH = MACOS_DIR / "Defrost.xcodeproj"

PUB_FIELD = "SPARKLE PUBLIC KEY"
PRIV_FIELD = "SPARKLE PRIVATE KEY"
PUBKEY_RE = re.compile(r"^[A-Za-z0-9+/=]{32,64}$")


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


def ensure_generate_keys() -> Path:
    if not PROJECT_PATH.exists():
        print("Generating Defrost.xcodeproj with XcodeGen...")
        subprocess.run(["xcodegen", "generate"], cwd=MACOS_DIR, check=True)

    gen_keys = find_sparkle_bin("generate_keys")
    if gen_keys is None:
        print("Resolving Swift Package dependencies to obtain Sparkle CLI tools...")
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

    if gen_keys is None:
        raise RuntimeError(f"Could not locate Sparkle's generate_keys binary under {DERIVED_DATA}.")
    return gen_keys


def secure_delete(path: Path) -> None:
    try:
        if path.exists():
            size = max(128, path.stat().st_size)
            with path.open("r+b") as f:
                f.write(b"\x00" * size)
                f.flush()
                os.fsync(f.fileno())
            path.unlink()
    except OSError:
        try:
            path.unlink(missing_ok=True)
        except OSError:
            pass


def read_keychain_pubkey(gen_keys: Path, account: str) -> str:
    res = subprocess.run(
        [str(gen_keys), "--account", account, "-p"],
        capture_output=True,
        text=True,
        check=True,
    )
    pub = res.stdout.strip()
    if not PUBKEY_RE.match(pub):
        raise RuntimeError("Failed to read a valid EdDSA public key from macOS Keychain.")
    return pub


def export_keychain_privkey(gen_keys: Path, account: str) -> str:
    fd, tmp_str = tempfile.mkstemp(prefix="defrost-sparkle-export-")
    os.close(fd)
    tmp_path = Path(tmp_str)
    try:
        # generate_keys -x refuses to overwrite an existing file
        tmp_path.unlink()
        subprocess.run(
            [str(gen_keys), "--account", account, "-x", str(tmp_path)],
            check=True,
        )
        os.chmod(tmp_path, 0o600)
        priv = tmp_path.read_text(encoding="utf-8").strip()
        if not priv:
            raise RuntimeError("Exported Sparkle private key was empty.")
        return priv
    finally:
        secure_delete(tmp_path)


def import_keychain_privkey(gen_keys: Path, account: str, private_key: str) -> str:
    fd, tmp_str = tempfile.mkstemp(prefix="defrost-sparkle-restore-")
    os.chmod(tmp_str, 0o600)
    tmp_path = Path(tmp_str)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(private_key.strip() + "\n")
        subprocess.run(
            [str(gen_keys), "--account", account, "-f", str(tmp_path)],
            check=True,
        )
        return read_keychain_pubkey(gen_keys, account)
    finally:
        secure_delete(tmp_path)


async def authenticate_1password(account_name: str, use_service_account: bool) -> Client:
    if use_service_account:
        token = os.environ.get("OP_SERVICE_ACCOUNT_TOKEN", "").strip()
        if not token:
            raise RuntimeError("--use-service-account requires OP_SERVICE_ACCOUNT_TOKEN to be set.")
        auth: str | DesktopAuth = token
    else:
        auth = DesktopAuth(account_name=account_name)

    return await Client.authenticate(
        auth=auth,
        integration_name="Defrost macOS Sparkle Setup",
        integration_version="v0.1.0",
    )


async def find_vault_id(client: Client, vault_name: str) -> str:
    vaults = await client.vaults.list()
    for v in vaults:
        if v.title == vault_name or v.id == vault_name:
            return v.id
    available = ", ".join(sorted(v.title for v in vaults))
    raise RuntimeError(f"1Password vault '{vault_name}' not found. Available vaults: {available}")


async def backup_to_1password(
    client: Client,
    vault_name: str,
    item_name: str,
    public_key: str,
    private_key: str,
) -> None:
    vault_id = await find_vault_id(client, vault_name)
    overviews = await client.items.list(vault_id)
    existing_overview = next((i for i in overviews if i.title == item_name), None)

    if existing_overview is not None:
        item = await client.items.get(vault_id, existing_overview.id)
        if item.sections:
            section_id = next(
                (s.id for s in item.sections if s.id == "add more"),
                item.sections[0].id,
            )
        else:
            section_id = "add more"
            item.sections.append(ItemSection(id=section_id, title=""))

        def upsert_field(title: str, value: str, field_type: ItemFieldType) -> None:
            for field in item.fields:
                if field.title == title:
                    field.value = value
                    field.field_type = field_type
                    if not field.section_id:
                        field.section_id = section_id
                    return
            item.fields.append(
                ItemField(
                    id=title.lower().replace(" ", "_"),
                    title=title,
                    section_id=section_id,
                    field_type=field_type,
                    value=value,
                )
            )

        upsert_field(PUB_FIELD, public_key, ItemFieldType.TEXT)
        upsert_field(PRIV_FIELD, private_key, ItemFieldType.CONCEALED)
        saved = await client.items.put(item)
        action = "Updated"
    else:
        params = ItemCreateParams(
            title=item_name,
            category=ItemCategory.SECURENOTE,
            vault_id=vault_id,
            sections=[ItemSection(id="add more", title="")],
            fields=[
                ItemField(
                    id="sparkle_public_key",
                    title=PUB_FIELD,
                    section_id="add more",
                    field_type=ItemFieldType.TEXT,
                    value=public_key,
                ),
                ItemField(
                    id="sparkle_private_key",
                    title=PRIV_FIELD,
                    section_id="add more",
                    field_type=ItemFieldType.CONCEALED,
                    value=private_key,
                ),
            ],
        )
        saved = await client.items.create(params)
        action = "Created"

    # Verify fields exist and are populated (without printing any secret value)
    saved_map = {f.title: bool(f.value) for f in saved.fields}
    if not (saved_map.get(PUB_FIELD) and saved_map.get(PRIV_FIELD)):
        raise RuntimeError(
            f"Verification failed: '{PUB_FIELD}' or '{PRIV_FIELD}' missing after saving '{vault_name}/{item_name}'."
        )

    print(f"{action} 1Password item '{vault_name}/{item_name}' with '{PUB_FIELD}' and concealed '{PRIV_FIELD}'.")
    print(f"Verified! Both '{PUB_FIELD}' and concealed '{PRIV_FIELD}' are saved in 1Password ({vault_name} / {item_name}).")


async def restore_from_1password(
    client: Client,
    vault_name: str,
    item_name: str,
    gen_keys: Path,
    sparkle_account: str,
) -> None:
    vault_id = await find_vault_id(client, vault_name)
    overviews = await client.items.list(vault_id)
    existing_overview = next((i for i in overviews if i.title == item_name), None)
    if existing_overview is None:
        raise RuntimeError(f"1Password item '{vault_name}/{item_name}' not found.")

    item = await client.items.get(vault_id, existing_overview.id)
    priv_field = next((f for f in item.fields if f.title == PRIV_FIELD and f.value), None)
    if priv_field is None:
        raise RuntimeError(f"Field '{PRIV_FIELD}' is missing or empty in '{vault_name}/{item_name}'.")

    restored_pub = import_keychain_privkey(gen_keys, sparkle_account, priv_field.value)
    print(f"Restored Sparkle EdDSA key into macOS Keychain (account: {sparkle_account}).")
    print(f"Public key (SUPublicEDKey): {restored_pub}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Set up Defrost Sparkle EdDSA keys in macOS Keychain with 1Password SDK backup & restore."
    )
    parser.add_argument(
        "--account",
        default="defrost",
        help="Sparkle Keychain account name (default: defrost)",
    )
    parser.add_argument(
        "--op-account",
        default=os.environ.get("OP_ACCOUNT", "my.1password.com"),
        help="1Password account name/URL for DesktopAuth (default: $OP_ACCOUNT or my.1password.com)",
    )
    parser.add_argument(
        "--op-vault",
        default="Projects",
        help="1Password vault name (default: Projects)",
    )
    parser.add_argument(
        "--op-item",
        default="Defrost",
        help="1Password item title (default: Defrost)",
    )
    parser.add_argument(
        "--use-service-account",
        action="store_true",
        help="Authenticate with OP_SERVICE_ACCOUNT_TOKEN instead of 1Password Desktop App",
    )
    parser.add_argument(
        "--restore-from-1password",
        action="store_true",
        help="Restore the Sparkle private key from 1Password into this Mac's Keychain",
    )
    parser.add_argument(
        "--skip-1password",
        action="store_true",
        help="Only create/display the Keychain key without backing up to 1Password",
    )
    return parser.parse_args()


async def run() -> int:
    args = parse_args()
    gen_keys = ensure_generate_keys()

    if args.restore_from_1password:
        print(f"=== Restoring Sparkle EdDSA Key from 1Password ({args.op_vault}/{args.op_item}) ===")
        client = await authenticate_1password(args.op_account, args.use_service_account)
        await restore_from_1password(client, args.op_vault, args.op_item, gen_keys, args.account)
        return 0

    print(f"=== Defrost Sparkle EdDSA Key Setup (account: {args.account}) ===")
    subprocess.run([str(gen_keys), "--account", args.account], check=True)
    pub_key = read_keychain_pubkey(gen_keys, args.account)
    print(f"\nActive public key (SUPublicEDKey): {pub_key}")

    if args.skip_1password:
        print("Skipping 1Password backup (--skip-1password).")
        return 0

    print(f"Backing up Sparkle EdDSA keypair to 1Password ({args.op_account} → {args.op_vault} / {args.op_item})...")
    priv_key = export_keychain_privkey(gen_keys, args.account)
    client = await authenticate_1password(args.op_account, args.use_service_account)
    await backup_to_1password(client, args.op_vault, args.op_item, pub_key, priv_key)

    print("\nTo restore on another Mac later, run:")
    print("  ./macos/scripts/setup_sparkle_keys.py --restore-from-1password")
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
