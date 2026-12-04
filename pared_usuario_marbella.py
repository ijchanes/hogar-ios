# Crea el usuario «pared» en HA Marbella (igual que el de Terralta: system-users, solo red local); la contraseña queda en
# ~/.config/homeassistant/pared-marbella (600). Uso: uv run -q --with websockets python pared_usuario_marbella.py
import sys, json, asyncio, secrets, os, websockets
sys.path.insert(0, "/mnt/nas/stacks/ha_automations")
from sismo import ha_creds
async def ws(server):
    base, tok = ha_creds(server)
    w = await websockets.connect(base.replace("http","ws")+"/api/websocket", max_size=None)
    await w.recv(); await w.send(json.dumps({"type":"auth","access_token":tok})); await w.recv()
    n=[0]
    async def c(m):
        n[0]+=1; await w.send(json.dumps({"id":n[0],**m}))
        while True:
            r=json.loads(await w.recv())
            if r.get("id")==n[0]: return r
    return w, c
async def main():
    _, ct = await ws("haos-bunker")
    t=[{k:u.get(k) for k in ("name","group_ids","local_only","is_owner")} for u in (await ct({"type":"config/auth/list"}))["result"] if u["name"].lower()=="pared"]
    print("terralta:", t)
    _, c = await ws("haos-marbella")
    users=(await c({"type":"config/auth/list"}))["result"]
    ex=[u for u in users if u["name"].lower()=="pared"]
    if ex: print("ya existe en marbella"); return
    g = t[0]["group_ids"] if t else ["system-users"]
    r=await c({"type":"config/auth/create","name":"Pared","group_ids":g,"local_only":True})
    uid=r["result"]["user"]["id"]
    # 2026-12-04 (dueño: entrar en Marbella desde el iPad con el mismo usuario): la misma contraseña que el «pared» de Terralta
    cred = dict(l.split(": ", 1) for l in open(os.path.expanduser("~/.config/homeassistant/pared-terralta")).read().splitlines() if ": " in l)
    pw = cred.get("contraseña") or secrets.token_urlsafe(12)
    r2=await c({"type":"config/auth_provider/homeassistant/create","user_id":uid,"username":"pared","password":pw})
    print("creado:", r2.get("success"), r2.get("error"))
    p=os.path.expanduser("~/.config/homeassistant/pared-marbella")
    with open(p,"w") as f: f.write("usuario: pared\ncontraseña: "+pw+"\n")
    os.chmod(p,0o600)
asyncio.run(main())
