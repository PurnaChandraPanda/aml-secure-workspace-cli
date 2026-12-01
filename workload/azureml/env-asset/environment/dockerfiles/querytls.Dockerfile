FROM mcr.microsoft.com/azureml/openmpi4.1.0-ubuntu22.04:20251130.v1

ENV PIP_DEFAULT_TIMEOUT=60 \
    PIP_RETRIES=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_PROGRESS_BAR=off \
    PYTHONUNBUFFERED=1

# ---------------------------------------------------------------------------
# 1. Container, network, Python, pip, and TLS information
# ---------------------------------------------------------------------------

RUN set -eux; \
    echo "===== OS ====="; \
    cat /etc/os-release; \
    echo "===== DNS configuration ====="; \
    cat /etc/resolv.conf; \
    echo "===== Proxy and pip environment ====="; \
    env | grep -iE 'http_proxy|https_proxy|no_proxy|pip_|REQUESTS_CA_BUNDLE|SSL_CERT_FILE|CURL_CA_BUNDLE|OPENSSL_CONF' || true; \
    echo "===== IPv4 routes ====="; \
    cat /proc/net/route || true; \
    echo "===== IPv6 routes ====="; \
    cat /proc/net/ipv6_route || true; \
    echo "===== Conda Python ====="; \
    command -v python; \
    python --version; \
    python -m pip --version; \
    python -c "import ssl; print('OpenSSL:', ssl.OPENSSL_VERSION)"; \
    python -c "import ssl; print('Verify paths:', ssl.get_default_verify_paths())"; \
    python -c "import certifi; print('certifi:', certifi.where())" || true; \
    python -m pip config debug; \
    echo "===== System Python ====="; \
    if [ -x /usr/bin/python3 ]; then \
        /usr/bin/python3 --version; \
        /usr/bin/python3 -c "import ssl; print('System OpenSSL:', ssl.OPENSSL_VERSION)"; \
        /usr/bin/python3 -c "import ssl; print('System verify paths:', ssl.get_default_verify_paths())"; \
    else \
        echo "/usr/bin/python3 is unavailable"; \
    fi

# ---------------------------------------------------------------------------
# 2. DNS resolution
# ---------------------------------------------------------------------------

RUN set -eux; \
    echo "===== pypi.org addresses ====="; \
    getent ahosts pypi.org; \
    echo "===== files.pythonhosted.org addresses ====="; \
    getent ahosts files.pythonhosted.org

# ---------------------------------------------------------------------------
# 3. Curl connectivity: default, IPv4, and IPv6
# ---------------------------------------------------------------------------

RUN set -eux; \
    echo "===== Default curl ====="; \
    curl -v --http1.1 \
        --connect-timeout 10 \
        --max-time 60 \
        -o /dev/null \
        https://pypi.org/simple/azureml-defaults/ \
        || true; \
    echo "===== IPv4 curl ====="; \
    curl -4 -v --http1.1 \
        --connect-timeout 10 \
        --max-time 60 \
        -o /dev/null \
        https://pypi.org/simple/azureml-defaults/ \
        || true; \
    echo "===== IPv6 curl ====="; \
    curl -6 -v --http1.1 \
        --connect-timeout 10 \
        --max-time 60 \
        -o /dev/null \
        https://pypi.org/simple/azureml-defaults/ \
        || true

# ---------------------------------------------------------------------------
# 4. Repeat the PyPI index request to test multiple CDN IPs
# ---------------------------------------------------------------------------

RUN set -eux; \
    for i in $(seq 1 5); do \
        echo "===== pypi.org curl attempt ${i} ====="; \
        date -u; \
        curl -4 --http1.1 -sS \
            --connect-timeout 10 \
            --max-time 60 \
            -o /dev/null \
            -w 'status=%{http_code} remote_ip=%{remote_ip} connect=%{time_connect}s tls=%{time_appconnect}s first_byte=%{time_starttransfer}s total=%{time_total}s bytes=%{size_download}\n' \
            https://pypi.org/simple/azureml-defaults/ \
            || echo "curl failed with exit code $?"; \
        sleep 2; \
    done

# ---------------------------------------------------------------------------
# 5. Extract the azureml-defaults 1.62.0 wheel URL
# ---------------------------------------------------------------------------

RUN set -eux; \
    curl -4 --http1.1 -fsS \
        --connect-timeout 10 \
        --max-time 60 \
        -o /tmp/azureml-defaults-index.html \
        https://pypi.org/simple/azureml-defaults/; \
    grep -o 'https://files.pythonhosted.org[^"]*' \
        /tmp/azureml-defaults-index.html \
        | grep -E 'azureml[_-]defaults-1\.62\.0[^"]*\.whl' \
        | head -n 1 \
        | cut -d'#' -f1 \
        > /tmp/azureml-defaults-package-url; \
    echo "===== Selected azureml-defaults 1.62.0 wheel ====="; \
    cat /tmp/azureml-defaults-package-url; \
    test -s /tmp/azureml-defaults-package-url

# ---------------------------------------------------------------------------
# 6. Download the selected wheel repeatedly with curl
# ---------------------------------------------------------------------------

RUN set -eux; \
    for i in $(seq 1 5); do \
        echo "===== files.pythonhosted.org curl attempt ${i} ====="; \
        date -u; \
        rm -f /tmp/azureml-defaults-package; \
        curl -4 --http1.1 -sS \
            --connect-timeout 10 \
            --max-time 120 \
            -o /tmp/azureml-defaults-package \
            -w 'status=%{http_code} remote_ip=%{remote_ip} connect=%{time_connect}s tls=%{time_appconnect}s first_byte=%{time_starttransfer}s total=%{time_total}s bytes=%{size_download}\n' \
            "$(cat /tmp/azureml-defaults-package-url)" \
            || echo "package download failed with exit code $?"; \
        ls -lh /tmp/azureml-defaults-package 2>/dev/null || true; \
        sleep 2; \
    done

# ---------------------------------------------------------------------------
# 7. Raw Conda Python TLS tests
#
# Tests:
# - IPv4 only
# - TLS 1.3 only
# - TLS 1.2 only
# - Every resolved IPv4 address
# - SNI preserved
# - Both pypi.org and files.pythonhosted.org
# ---------------------------------------------------------------------------

RUN python -u - <<'PY'
import pathlib
import socket
import ssl
import time
import urllib.parse

index_url = "https://pypi.org/simple/azureml-defaults/"

package_url = pathlib.Path(
    "/tmp/azureml-defaults-package-url"
).read_text().strip()

targets = [
    ("PyPI index", index_url),
    ("Package wheel", package_url),
]

print("===== Conda Python raw TLS diagnostics =====", flush=True)
print("Python OpenSSL:", ssl.OPENSSL_VERSION, flush=True)
print("Verify paths:", ssl.get_default_verify_paths(), flush=True)


def resolve_ipv4(hostname):
    results = socket.getaddrinfo(
        hostname,
        443,
        family=socket.AF_INET,
        type=socket.SOCK_STREAM,
    )

    return sorted({
        result[4][0]
        for result in results
    })


def test_tls(label, url, ip_address, tls_version):
    parsed = urllib.parse.urlsplit(url)

    hostname = parsed.hostname
    path = parsed.path or "/"

    if parsed.query:
        path = f"{path}?{parsed.query}"

    if tls_version == ssl.TLSVersion.TLSv1_3:
        protocol_name = "TLS 1.3"
    else:
        protocol_name = "TLS 1.2"

    print(
        f"\n===== {label}: {protocol_name} "
        f"{hostname} via {ip_address} =====",
        flush=True,
    )

    context = ssl.create_default_context()
    context.minimum_version = tls_version
    context.maximum_version = tls_version

    raw_socket = None
    tls_socket = None
    total_started = time.monotonic()

    try:
        tcp_started = time.monotonic()

        raw_socket = socket.create_connection(
            (ip_address, 443),
            timeout=15,
        )

        print(
            "TCP connected:",
            f"{time.monotonic() - tcp_started:.3f}s",
            flush=True,
        )

        raw_socket.settimeout(15)

        tls_started = time.monotonic()

        tls_socket = context.wrap_socket(
            raw_socket,
            server_hostname=hostname,
        )

        print(
            "TLS connected:",
            tls_socket.version(),
            tls_socket.cipher(),
            f"elapsed={time.monotonic() - tls_started:.3f}s",
            flush=True,
        )

        certificate = tls_socket.getpeercert()

        print(
            "Certificate subject:",
            certificate.get("subject"),
            flush=True,
        )

        print(
            "Certificate issuer:",
            certificate.get("issuer"),
            flush=True,
        )

        request = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {hostname}\r\n"
            "User-Agent: python-raw-tls-diagnostic/1.0\r\n"
            "Accept: */*\r\n"
            "Accept-Encoding: identity\r\n"
            "Connection: close\r\n"
            "\r\n"
        )

        tls_socket.sendall(request.encode("ascii"))

        first_chunk = tls_socket.recv(4096)

        if not first_chunk:
            raise RuntimeError(
                "TLS completed, but no HTTP response was received"
            )

        status_line = first_chunk.split(b"\r\n", 1)[0]

        print(
            "HTTP response:",
            status_line.decode(
                "iso-8859-1",
                errors="replace",
            ),
            flush=True,
        )

    except Exception as exc:
        print(
            "FAILED:",
            type(exc).__name__,
            repr(exc),
            f"total_elapsed={time.monotonic() - total_started:.3f}s",
            flush=True,
        )

    finally:
        if tls_socket is not None:
            try:
                tls_socket.close()
            except Exception:
                pass
        elif raw_socket is not None:
            try:
                raw_socket.close()
            except Exception:
                pass


for target_label, target_url in targets:
    target = urllib.parse.urlsplit(target_url)
    target_host = target.hostname
    addresses = resolve_ipv4(target_host)

    print(
        f"\n===== {target_label}: resolved IPv4 addresses =====",
        flush=True,
    )

    for address in addresses:
        print(address, flush=True)

    for address in addresses:
        test_tls(
            target_label,
            target_url,
            address,
            ssl.TLSVersion.TLSv1_3,
        )

        test_tls(
            target_label,
            target_url,
            address,
            ssl.TLSVersion.TLSv1_2,
        )
PY

# ---------------------------------------------------------------------------
# 8. Conda Python urllib with IPv4 forced
# ---------------------------------------------------------------------------

RUN python -u - <<'PY'
import pathlib
import socket
import ssl
import time
import urllib.request

index_url = "https://pypi.org/simple/azureml-defaults/"

package_url = pathlib.Path(
    "/tmp/azureml-defaults-package-url"
).read_text().strip()

original_getaddrinfo = socket.getaddrinfo


def ipv4_only_getaddrinfo(
    host,
    port,
    family=0,
    type=0,
    proto=0,
    flags=0,
):
    return original_getaddrinfo(
        host,
        port,
        socket.AF_INET,
        type,
        proto,
        flags,
    )


socket.getaddrinfo = ipv4_only_getaddrinfo

print("===== Conda Python urllib IPv4-only tests =====", flush=True)
print("OpenSSL:", ssl.OPENSSL_VERSION, flush=True)

for url in (index_url, package_url):
    print(
        f"\n===== urllib request: {url} =====",
        flush=True,
    )

    started = time.monotonic()

    try:
        with urllib.request.urlopen(
            url,
            timeout=30,
        ) as response:
            body = response.read()

            print("status:", response.status, flush=True)
            print("bytes:", len(body), flush=True)
            print(
                "server:",
                response.headers.get("server"),
                flush=True,
            )
            print(
                "elapsed:",
                f"{time.monotonic() - started:.3f}s",
                flush=True,
            )

    except Exception as exc:
        print(
            "FAILED:",
            type(exc).__name__,
            repr(exc),
            f"elapsed={time.monotonic() - started:.3f}s",
            flush=True,
        )
PY

# ---------------------------------------------------------------------------
# 9. System Python comparison
#
# This intentionally avoids putting a heredoc inside an if/else statement.
# ---------------------------------------------------------------------------

RUN set -eux; \
    if [ -x /usr/bin/python3 ]; then \
        echo "===== System Python urllib test ====="; \
        /usr/bin/python3 -u -c "import ssl, time, urllib.request; url='https://pypi.org/simple/azureml-defaults/'; started=time.monotonic(); print('OpenSSL:', ssl.OPENSSL_VERSION, flush=True); response=urllib.request.urlopen(url, timeout=30); body=response.read(); print('status:', response.status, flush=True); print('bytes:', len(body), flush=True); print('elapsed:', round(time.monotonic()-started, 3), flush=True)"; \
    else \
        echo "/usr/bin/python3 is unavailable; skipping system Python test"; \
    fi

# ---------------------------------------------------------------------------
# 10. Actual pip test
# ---------------------------------------------------------------------------

RUN python -m pip install \
    --index-url https://pypi.org/simple \
    --timeout 60 \
    --retries 1 \
    --no-cache-dir \
    --disable-pip-version-check \
    --progress-bar off \
    -vvv \
    azureml-defaults==1.62.0


RUN echo "PyPI azureml-defaults 1.62.0 diagnostics completed successfully"
