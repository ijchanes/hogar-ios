#!/usr/bin/env python3
"""Estado de las últimas cargas a App Store Connect (2026-10-30). `mac.sh testflight` solo ve que la subida terminó; el
procesamiento de Apple puede fallar después (p. ej. 90626: «iPhone» en la descripción de un App Intent) y el build ni
aparece en TestFlight. Corre EN EL MAC (`./mac.sh estado`): firma el JWT con la clave de API (~/.config/hogar-build) y
openssl, sin dependencias. Nunca imprime el token."""
import base64, json, os, subprocess, sys, time, urllib.request, urllib.error

K, I = "34D7M8KL8N", "69a6de88-87b9-47e3-e053-5b8c7c11a4d1"
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=")


def token():
    h = b64(json.dumps({"alg": "ES256", "kid": K, "typ": "JWT"}).encode())
    p = b64(json.dumps({"iss": I, "iat": int(time.time()), "exp": int(time.time()) + 600, "aud": "appstoreconnect-v1"}).encode())
    der = subprocess.run(["/usr/bin/openssl", "dgst", "-sha256", "-sign", os.path.expanduser(f"~/.config/hogar-build/AuthKey_{K}.p8")],
                         input=h + b"." + p, capture_output=True, check=True).stdout
    # firma DER (SEQUENCE de dos INTEGER) → r||s de 32 bytes, como pide ES256 en un JWT
    i = 2 if der[1] < 0x80 else 3
    rl = der[i + 1]; r = der[i + 2:i + 2 + rl]; j = i + 2 + rl; s = der[j + 2:j + 2 + der[j + 1]]
    return (h + b"." + p + b"." + b64(r.lstrip(b"\0").rjust(32, b"\0") + s.lstrip(b"\0").rjust(32, b"\0"))).decode()


def get(tok, u):
    return json.load(urllib.request.urlopen(urllib.request.Request("https://api.appstoreconnect.apple.com" + u,
                                                                   headers={"Authorization": "Bearer " + tok}), timeout=60))


if __name__ == "__main__":
    t = token()
    app = get(t, "/v1/apps?filter[bundleId]=cl.terralta.hogar")["data"][0]["id"]
    for x in get(t, f"/v1/apps/{app}/buildUploads?limit={sys.argv[1] if len(sys.argv) > 1 else 3}")["data"]:
        a = x["attributes"]; st = a["state"]
        print(f"{a['cfBundleShortVersionString']} ({a['cfBundleVersion']}) · {st['state']}")
        for k in ("errors", "warnings"):
            for e in st.get(k, []):
                print(f"   {k[:-1]} {e.get('code')}: {e.get('description')}")
