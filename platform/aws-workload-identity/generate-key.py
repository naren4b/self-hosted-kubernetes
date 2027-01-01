#!/usr/bin/env python3
"""Generate one cluster signing key and its public JWKS. No AWS calls."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="New per-cluster .local directory")
    output = parser.parse_args().directory
    os.umask(0o077)

    # Refuse to overwrite an existing signing key, including after a partial failure.
    output.mkdir(parents=True, mode=0o700, exist_ok=False)
    private = output / "sa.key"
    public = output / "sa.pub"

    subprocess.run(
        ["openssl", "genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048",
         "-pkeyopt", "rsa_keygen_pubexp:65537", "-out", str(private)],
        check=True,
    )
    private.chmod(0o600)
    subprocess.run(["openssl", "pkey", "-in", str(private), "-pubout", "-out", str(public)], check=True)
    der = subprocess.check_output(["openssl", "pkey", "-pubin", "-in", str(public), "-outform", "DER"])
    modulus = subprocess.check_output(
        ["openssl", "rsa", "-pubin", "-in", str(public), "-modulus", "-noout"], text=True
    ).strip().split("=", 1)[1]
    jwks = {"keys": [{
        "kty": "RSA",
        "use": "sig",
        "alg": "RS256",
        "kid": b64url(hashlib.sha256(der).digest()),
        "n": b64url(bytes.fromhex(modulus)),
        "e": b64url((65537).to_bytes(3, "big")),
    }]}
    (output / "jwks.json").write_text(json.dumps(jwks, indent=2) + "\n", encoding="utf-8")
    print(f"Created key material in {output}. Publish only jwks.json.")


if __name__ == "__main__":
    main()
