"""proton-mcp's command line.

    python -m proton_mcp serve                      the MCP server
    python -m proton_mcp matrix show mail|token     print a matrix
    python -m proton_mcp check TOKEN FROM TO        whether a token may send

Every path has a default that matches compose.yaml; the flags exist for
development and tests. Secrets are read from files, never from the
environment.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from .matrix import (
    Matrices,
    MatrixError,
    load_mail_matrix,
    load_token_matrix,
    normalize_address,
    render_mail_matrix,
    render_token_matrix,
)
from .tokens import load_secrets


def _arguments(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="proton-mcp")
    parser.add_argument(
        "--config",
        type=Path,
        default=Path("/etc/proton-mcp"),
        help="folder holding mail-auth-matrix.csv and token-auth-matrix.csv",
    )
    parser.add_argument(
        "--secrets",
        type=Path,
        default=Path("/run/secrets"),
        help="folder holding auth_tokens, proton_address and proton_bridge_password",
    )
    parser.add_argument(
        "--state",
        type=Path,
        default=Path("/var/lib/proton-mcp"),
        help="folder for Bridge's pinned certificate",
    )
    commands = parser.add_subparsers(dest="command", required=True)

    serve = commands.add_parser("serve", help="run the MCP server")
    serve.add_argument(
        "--host",
        default="0.0.0.0",  # noqa: S104 compose publishes it on 127.0.0.1 only
        help="the address inside the container; compose publishes it on 127.0.0.1 only",
    )
    serve.add_argument("--port", type=int, default=8080)
    serve.add_argument(
        "--public-port",
        type=int,
        help="the port clients connect to, when the host publishes another one; "
        "default: --port",
    )

    matrix = commands.add_parser("matrix", help="print a matrix")
    matrix.add_argument("action", choices=["show"])
    matrix.add_argument("which", choices=["mail", "token"])

    check = commands.add_parser(
        "check", help="whether a token may send from one address to another"
    )
    check.add_argument("token")
    check.add_argument("sender")
    check.add_argument("recipient")
    return parser.parse_args(argv)


def load_matrices(config: Path, secrets: Path) -> Matrices:
    mail = load_mail_matrix(config / "mail-auth-matrix.csv")
    names = load_secrets(secrets / "auth_tokens").keys()
    tokens = load_token_matrix(
        config / "token-auth-matrix.csv",
        mail,
        names,
        secrets_path=secrets / "auth_tokens",
    )
    return Matrices(mail=mail, tokens=tokens)


def _read_secret(path: Path) -> str:
    try:
        value = path.read_text(encoding="utf-8").strip()
    except OSError as error:
        raise MatrixError(path, None, None, f"cannot read: {error.strerror}") from None
    if not value:
        raise MatrixError(path, None, None, "is empty")
    return value


def serve(args: argparse.Namespace, matrices: Matrices) -> None:
    import uvicorn

    from .audit import Audit
    from .bridge import Bridge, Pin
    from .server import build_app
    from .tokens import TokenTable
    from .tools import Tools

    bridge = Bridge(
        username=_read_secret(args.secrets / "proton_address"),
        password=_read_secret(args.secrets / "proton_bridge_password"),
        pin=Pin(args.state / "bridge-cert.sha256"),
    )
    table = TokenTable(load_secrets(args.secrets / "auth_tokens"))
    app = build_app(
        Tools(matrices=matrices, mailbox=bridge, audit=Audit()),
        table,
        args.public_port or args.port,
    )
    uvicorn.run(
        app,
        host=args.host,
        port=args.port,
        server_header=False,
        proxy_headers=False,
        access_log=False,
        log_level="warning",
    )


def main(argv: list[str] | None = None) -> int:
    args = _arguments(argv)
    try:
        matrices = load_matrices(args.config, args.secrets)
    except MatrixError as error:
        print(f"proton-mcp: {error}", file=sys.stderr)
        return 2
    if args.command == "matrix":
        if args.which == "mail":
            print(render_mail_matrix(matrices.mail))
        else:
            print(render_token_matrix(matrices.tokens))
        return 0
    if args.command == "check":
        for value in (args.sender, args.recipient):
            if normalize_address(value) is None:
                print(f"proton-mcp: '{value}' is not a plain address", file=sys.stderr)
                return 2
        result = matrices.explain(args.token, args.sender, args.recipient)
        print(result)
        return 0 if result.startswith("allowed") else 1
    try:
        serve(args, matrices)
    except MatrixError as error:
        print(f"proton-mcp: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
