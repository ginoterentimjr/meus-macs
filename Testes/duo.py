import sys,os,asyncio, struct, json, time
from aiohttp import web, WSMsgType
from playwright.async_api import async_playwright
W='Resources/web/'; FW,FH=1512,982
ev=[]
AUTO='''
;if(location.hash==='#auto'){localStorage.setItem('ajuda-vista','1');const t=setInterval(()=>{const b=document.querySelector('.mac .principal');if(!b)return;clearInterval(t);b.click();$('usuario').value='g';$('senha').value='x';$('form-acesso').requestSubmit();
setInterval(()=>{const c=document.querySelector('#tela-remota canvas')?.getBoundingClientRect(),e=getComputedStyle($('controle')),m=getComputedStyle($('medida'));fetch('/medidas?q='+encodeURIComponent(JSON.stringify({w:innerWidth,h:innerHeight,tela:[screen.width,screen.height],inset:[e.paddingTop,e.paddingRight,m.paddingBottom,e.paddingLeft],cls:$('controle').className,img:c&&[c.width,c.height],duo,ios,estado:$('estado-controle').hidden,ua:navigator.userAgent})))},4000)},500)}
''' 
def quadro_px():
    row=bytearray()
    out=bytearray()
    for y in range(FH):
        for x in range(0,FW):
            if y<24: c=(230,225,215)
            elif 200<x<1100 and 120<y<760: c=(250,250,250) if y>150 else (205,200,195)
            else: c=(60+y//12,80,120)
            if 230<x<900 and 180<y<720 and (y//14)%2==0: c=(90,90,90)
            out+=bytes((c[2],c[1],c[0],255))
    return bytes(out)
PX=quadro_px()
async def ctl(req):
    ws=web.WebSocketResponse(protocols=('binary',)); await ws.prepare(req)
    buf=bytearray()
    async def rd(n):
        while len(buf)<n:
            m=await ws.receive()
            if m.type!=WSMsgType.BINARY: raise EOFError
            buf.extend(m.data)
        r=bytes(buf[:n]); del buf[:n]; return r
    try:
        await ws.send_bytes(b'RFB 003.008\n'); await rd(12)
        await ws.send_bytes(b'\x01\x01'); await rd(1); await ws.send_bytes(b'\0\0\0\0'); await rd(1)
        nm=b'Mac'; await ws.send_bytes(struct.pack('>HH',FW,FH)+struct.pack('>BBBBHHHBBBxxx',32,24,0,1,255,255,255,16,8,0)+struct.pack('>I',len(nm))+nm)
        first=True
        while True:
            t=(await rd(1))[0]
            if t==0: await rd(19)
            elif t==2:
                _,n=struct.unpack('>BH',await rd(3)); await rd(4*n)
            elif t==3:
                await rd(9)
                if first:
                    first=False; # noVNC pede RGBX
                    p=bytearray(PX); p[0::4],p[2::4]=PX[2::4],PX[0::4]
                    await ws.send_bytes(struct.pack('>BxH',0,1)+struct.pack('>HHHHi',0,0,FW,FH,0)+bytes(p))
            elif t==4:
                d,k=struct.unpack('>BxxI',await rd(7)); ev.append(('k',d,k))
            elif t==5:
                m,x,y=struct.unpack('>BHH',await rd(5)); ev.append(('p',m,x,y))
            else: print('msg?',t); break
    except EOFError: pass
    return ws
async def macs(r): return web.json_response([dict(id='m',nome='MacBook Pro',modelo='MacBook Pro',ligado=True,tela=False,controle=True,bloqueado=False,ocioso=5,bateria=80)])
async def main():
    app=web.Application()
    app.router.add_get('/api/eu',lambda r:web.json_response(dict(estado='autorizado',nome='Samsung')))
    app.router.add_get('/api/macs',macs); app.router.add_get('/api/controle',ctl)
    app.router.add_post('/api/registro',lambda r:web.json_response({}))
    CSP="default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' blob: data:; font-src 'self'; connect-src 'self'; manifest-src 'self'"
    async def f(r):
        if r.match_info['n']=='app.js': return web.Response(text=open(W+'app.js').read()+AUTO,content_type='text/javascript')
        if r.match_info['n']=='medidas': print('MEDIDAS',r.query.get('q'),flush=True); return web.Response()
        n=r.match_info['n'] or 'index.html'
        for d in (W,'Resources/','Resources/fonts/'):
            if os.path.isfile(d+n): return web.FileResponse(d+n,headers={'Content-Security-Policy':CSP})
        return web.Response(status=404)
    app.router.add_get('/{n:[^/]*}',f)
    run=web.AppRunner(app); await run.setup(); await web.TCPSite(run,'127.0.0.1',8765).start()
    falhas=0
    def ok(n,c,x=''):
        nonlocal falhas; print('✓' if c else '✗ FALHOU',n,x); falhas+=not c
    if 'servir' in sys.argv: await asyncio.sleep(900); return
    async with async_playwright() as p:
        b=await p.webkit.launch(); os.makedirs('fotos',exist_ok=True)
        c=await b.new_context(viewport=dict(width=382,height=580),screen=dict(width=466,height=678),user_agent='Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.1 Mobile/15E148 Safari/604.1',device_scale_factor=2,is_mobile=True,has_touch=True)
        g=await c.new_page(); erros=[]; g.on('pageerror',lambda e:erros.append(str(e)))
        await g.goto('http://127.0.0.1:8765/#auto'); await g.wait_for_selector('#tela-remota canvas',timeout=30000); await g.wait_for_selector('#estado-controle',state='hidden',timeout=40000); await g.wait_for_timeout(1500)
        await g.click('#modo')
        for n,w,h in (('fechado',382,580),('deitado',594,368),('aberto-pe',669,867),('aberto',951,585)):
            await g.set_viewport_size(dict(width=w,height=h)); await g.wait_for_timeout(1200); await g.screenshot(path=f'fotos/webkit-{n}.png')
            bx=await g.locator('#tela-remota canvas').bounding_box(); ev.clear()
            await g.touchscreen.tap(bx['x']+bx['width']*.3,bx['y']+bx['height']*.6); await g.wait_for_timeout(300)
            m=[e for e in ev if e[0]=='p' and e[1]==1]; ok('webkit '+n,len(m)==1 and abs(m[0][2]-FW*.3)<8 and abs(m[0][3]-FH*.6)<8,(bx,m))
        ok('sem erros',not erros,erros); await b.close()
    print('FALHAS',falhas)
asyncio.run(main())
