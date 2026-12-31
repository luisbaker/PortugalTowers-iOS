#!/usr/bin/env python3
"""Testa os servidores de speedtest da app, sem Mac e em segundos.

- Cada servidor Ookla de `SpeedTestServers.swift`: DNS, TCP na porta 8080, certificado TLS válido
  para o nome (o erro que já partiu os testes com os nomes curtos), descarga e envio pequenos.
- Os logótipos dos operadores no catálogo de imagens: o ficheiro existe e é um PNG válido.

Escreve uma tabela no resumo da execução do GitHub Actions e sai com erro se alguma coisa falhar.
Só usa a biblioteca padrão do Python.
"""
import concurrent.futures as cf
import json
import os
import re
import socket
import ssl
import struct
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SERVERS = ROOT / "PortugalTowers/Features/Speedtest/Engine/SpeedTestServers.swift"
OPERATOR = ROOT / "PortugalTowers/Theme/Operator.swift"
ASSETS = ROOT / "PortugalTowers/Assets.xcassets"
TIMEOUT = 12
UA = "PortugalTowers-CI/1.0"
DOWNLOAD_BYTES = 500_000
UPLOAD_BYTES = 200_000



def parse_servers():
    text = SERVERS.read_text(encoding="utf-8")
    pattern = re.compile(r'SpeedTestServer\("([^"]+)",\s*"([^"]+)",\s*region:\s*\.(\w+),\s*host:\s*"([^"]+)"')
    servers, seen = [], set()
    for op, city, region, host in pattern.findall(text):
        if host in seen:  # o `preferred` aparece duas vezes (definição e lista)
            continue
        seen.add(host)
        servers.append((op, city, host))
    if len(servers) < 5:
        sys.exit(f"Só encontrei {len(servers)} servidores em {SERVERS.name}: o formato mudou?")
    return servers


def http(sock_host, method, path, body=b""):
    """Um pedido HTTP/1.1 por TLS verificado; devolve (estado, bytes do corpo, ms do TLS)."""
    t0 = time.monotonic()
    raw = socket.create_connection((sock_host, 8080), timeout=TIMEOUT)
    tcp_ms = (time.monotonic() - t0) * 1000
    ctx = ssl.create_default_context()
    t1 = time.monotonic()
    with ctx.wrap_socket(raw, server_hostname=sock_host) as s:
        tls_ms = (time.monotonic() - t1) * 1000
        head = (f"{method} {path} HTTP/1.1\r\nHost: {sock_host}:8080\r\nUser-Agent: {UA}\r\n"
                f"Accept-Encoding: identity\r\nCache-Control: no-cache\r\nConnection: close\r\n")
        if method == "POST":
            head += f"Content-Type: application/octet-stream\r\nContent-Length: {len(body)}\r\n"
        s.sendall(head.encode() + b"\r\n" + body)
        data = b""
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
    header, _, payload = data.partition(b"\r\n\r\n")
    status = int(header.split(b" ", 2)[1]) if header.startswith(b"HTTP/") else 0
    return status, len(payload), tcp_ms, tls_ms


def check_server(entry):
    op, city, host = entry
    result = {"op": op, "city": city, "host": host, "ok": False}
    try:
        socket.getaddrinfo(host, 8080)
    except OSError as e:
        result["error"] = f"DNS: {e.strerror or e}"
        return result
    try:
        t = time.monotonic()
        status, size, tcp_ms, tls_ms = http(host, "GET", f"/download?size={DOWNLOAD_BYTES}&r={int(t * 1000)}")
        down_s = time.monotonic() - t
        result.update(tcp_ms=tcp_ms, tls_ms=tls_ms)
        if status != 200 or size < DOWNLOAD_BYTES * 0.9:
            result["error"] = f"descarga: HTTP {status}, {size} bytes"
            return result
        result["down_mbps"] = size * 8 / down_s / 1e6
        status, _, _, _ = http(host, "POST", f"/upload?r={int(time.monotonic() * 1000)}", os.urandom(UPLOAD_BYTES))
        if status != 200:
            result["error"] = f"envio: HTTP {status}"
            return result
        result["ok"] = True
    except ssl.SSLCertVerificationError as e:
        result["error"] = f"certificado: {e.verify_message}"
    except (OSError, ValueError, IndexError) as e:
        result["error"] = f"{type(e).__name__}: {e}"
    return result



def check_logos():
    names = re.findall(r'case\s+\w+\s*=\s*"([^"]+)"', OPERATOR.read_text(encoding="utf-8"))
    results = []
    for name in names:
        imageset = ASSETS / f"logo_operator_{name.lower()}.imageset"
        try:
            contents = json.loads((imageset / "Contents.json").read_text(encoding="utf-8"))
            files = [i["filename"] for i in contents.get("images", []) if i.get("filename")]
            if not files:
                raise ValueError("Contents.json sem ficheiro")
            for f in files:
                data = (imageset / f).read_bytes()
                if data[:8] != b"\x89PNG\r\n\x1a\n":
                    raise ValueError(f"{f} não é PNG")
                w, h = struct.unpack(">II", data[16:24])
                if min(w, h) < 64:
                    raise ValueError(f"{f} tem só {w}×{h}")
            results.append((name, True, f"{w}×{h}"))
        except (OSError, ValueError, KeyError) as e:
            results.append((name, False, str(e)))
    return results


def main():
    servers = parse_servers()
    with cf.ThreadPoolExecutor(max_workers=16) as pool:
        server_results = list(pool.map(check_server, servers))
    logo_results = check_logos()

    lines = ["## Servidores Ookla", "", "| | Operador | Cidade | Host | TCP | TLS | Descarga | Erro |",
             "|---|---|---|---|---|---|---|---|"]
    for r in server_results:
        lines.append("| {} | {} | {} | `{}` | {} | {} | {} | {} |".format(
            "✅" if r["ok"] else "❌", r["op"], r["city"], r["host"],
            f'{r["tcp_ms"]:.0f} ms' if "tcp_ms" in r else "", f'{r["tls_ms"]:.0f} ms' if "tls_ms" in r else "",
            f'{r["down_mbps"]:.0f} Mbit/s' if "down_mbps" in r else "", r.get("error", "")))
    lines += ["", "## Logótipos dos operadores", "", "| | Operador | Resultado |", "|---|---|---|"]
    lines += [f"| {'✅' if ok else '❌'} | {n} | {msg} |" for n, ok, msg in logo_results]
    report = "\n".join(lines)
    print(report)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(report + "\n")

    failed = [r for r in server_results if not r["ok"]]
    failed_logos = [n for n, ok, _ in logo_results if not ok]
    for r in failed:
        print(f"::error title=Servidor Ookla::{r['op']} {r['city']} ({r['host']}): {r['error']}")
    for n in failed_logos:
        print(f"::error title=Logótipo::{n}")
    print(f"\n{len(server_results) - len(failed)}/{len(server_results)} servidores, "
          f"{len(logo_results) - len(failed_logos)}/{len(logo_results)} logótipos.")
    sys.exit(1 if failed or failed_logos else 0)


if __name__ == "__main__":
    main()
