import Metal
import SceneKit

/// Everything the wall is made from that's worth keeping between rebuilds. Used from the build queue and its helpers, and emptied when the theme goes away.
enum RackStore {
    static let queue = DispatchQueue(label: "keydeck.rack", qos: .userInitiated)
    private static let lock = NSRecursiveLock()
    private struct Weak { weak var it: AnyObject? }
    nonisolated(unsafe) private static var shapes: [String: SCNGeometry] = [:]      // a fixed set: one per bow, plus the fittings
    nonisolated(unsafe) private static var pool: [String: Weak] = [:]
    nonisolated(unsafe) static var signs: [String: CGImage] = [:]      // build queue only
    nonisolated(unsafe) private static var made: Surfaces?
    static var surfaces: Surfaces { lock.withLock { if let made { return made }; let s = Surfaces(); made = s; return s } }
    static func shape(_ id: String, _ make: () -> SCNGeometry) -> SCNGeometry {
        if let g = lock.withLock({ shapes[id] }) { return g }
        let g = make(); lock.withLock { shapes[id] = g }
        return g
    }
    /// One object for everyone who needs the same thing, gone when the last of them is.
    static func shared<T: AnyObject>(_ id: String, _ make: () -> T) -> T {
        if let t = lock.withLock({ pool[id]?.it as? T }) { return t }
        let t = make()
        lock.withLock { if pool.count > 200 { pool = pool.filter { $0.value.it != nil } }; pool[id] = Weak(it: t) }
        return t
    }
    /// Builds off the main thread. SceneKit batches changes by thread and this queue has no run loop to send them off,
    /// so without a transaction of its own a part's first state could arrive after the main thread has already changed it.
    static func build<T>(_ work: @escaping () -> T, then: @escaping @MainActor (T) -> Void) {
        queue.async {
            SCNTransaction.begin(); SCNTransaction.disableActions = true
            nonisolated(unsafe) let made = work()
            SCNTransaction.commit(); SCNTransaction.flush()
            DispatchQueue.main.async { MainActor.assumeIsolated { then(made) } }
        }
    }
    static func purge() { lock.withLock { shapes = [:]; pool = [:]; made = nil }; signs = [:] }
}

/// A logo fired in enamel: its picture and its relief.
final class Medal {
    let color, relief: MTLTexture?
    init(_ color: MTLTexture?, _ relief: MTLTexture?) { self.color = color; self.relief = relief }
}

enum RackGPU {
    static let device = MTLCreateSystemDefaultDevice()
    static let commands = device?.makeCommandQueue()

    /// Moves pixels into private GPU memory with smaller copies for distance, and keeps nothing on the way.
    static func upload(_ p: UnsafeRawPointer, _ w: Int, _ h: Int, _ f: MTLPixelFormat) -> MTLTexture? {
        guard let device, let buf = device.makeBuffer(bytes: p, length: w * h * 4, options: .storageModeShared), let cb = commands?.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { b.endEncoding(); return nil }
        b.copy(from: buf, sourceOffset: 0, sourceBytesPerRow: w * 4, sourceBytesPerImage: w * h * 4, sourceSize: MTLSize(width: w, height: h, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        if t.mipmapLevelCount > 1 { b.generateMipmaps(for: t) }
        b.endEncoding(); cb.commit()
        return t
    }
}

/// Wall, walnut, leather and the room the metal reflects, computed on the GPU when first asked for.
final class Surfaces {
    typealias Pair = (MTLTexture, MTLTexture)
    let device = RackGPU.device
    private let commands = RackGPU.commands, library: MTLLibrary?
    private var pairs: [String: Pair] = [:]
    private let lock = NSRecursiveLock()
    /// Made fresh each time. SceneKit turns it into its own reflection maps, so there's nothing to gain by keeping it.
    var room: CGImage? { run("room", 512, 256, [.rgba32Float], shared: true)?.first.flatMap(Self.image) }
    /// Makes everything one look needs, ahead of time.
    func warm(_ kind: String, px: CGFloat) { _ = wall(kind, px: px); _ = walnut; _ = leather }

    init() { library = try? device?.makeLibrary(source: Self.source, options: nil) }

    var walnut: Pair? { pair("walnut", 1536, 384) }
    var leather: Pair? { pair("leather", 512, 512) }
    /// Full grain for the one tag held up close. Not kept.
    var fineLeather: Pair? { make("leather", 1024, 1024, 1024) }
    /// A wall repeats every 1000 points, seen straight on at a fixed distance, so it needs no smaller copies. Soft-colored walls carry their detail in the relief.
    func wall(_ kind: String, px: CGFloat) -> Pair? {
        lock.lock(); defer { lock.unlock() }
        let fn = ["walnut": "boards", "baize": "baize", "brick": "brick"][kind] ?? "plaster"
        for k in ["boards", "baize", "brick", "plaster"] where k != fn { pairs[k] = nil }     // one wall at a time
        let n = px > 1 ? 1536 : 1024
        if let p = pairs[fn] { return p }
        pairs[fn] = make(fn, n, n, fn == "plaster" || fn == "baize" ? 1024 : n, mips: false)
        return pairs[fn]
    }
    private func pair(_ fn: String, _ w: Int, _ h: Int) -> Pair? {
        lock.lock(); defer { lock.unlock() }
        if let p = pairs[fn] { return p }
        let p = make(fn, w, h, w); pairs[fn] = p
        return p
    }
    /// Color and relief. `c` is the width of the color map, which can be smaller.
    private func make(_ fn: String, _ w: Int, _ h: Int, _ c: Int, mips: Bool = true) -> Pair? {
        // Color is written gamma-encoded and read back as sRGB.
        func one(_ w: Int, _ h: Int) -> [MTLTexture]? { run(fn, w, h, [.rgba8Unorm, .rgb10a2Unorm], mips: mips) }
        guard let t = one(w, h), let color = c == w ? t[0] : one(c, h * c / w)?[0], let srgb = color.makeTextureView(pixelFormat: .rgba8Unorm_srgb) else { return nil }
        return (srgb, t[1])
    }
    private func run(_ fn: String, _ w: Int, _ h: Int, _ outs: [MTLPixelFormat], shared: Bool = false, mips: Bool = true) -> [MTLTexture]? {
        guard let device, let f = library?.makeFunction(name: fn), let pipe = try? device.makeComputePipelineState(function: f), let cb = commands?.makeCommandBuffer() else { return nil }
        var texs: [MTLTexture] = []
        for o in outs {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: o, width: w, height: h, mipmapped: mips && !shared)
            d.usage = [.shaderRead, .shaderWrite, .pixelFormatView]; d.storageMode = shared ? .shared : .private
            guard let t = device.makeTexture(descriptor: d) else { return nil }
            texs.append(t)
        }
        guard let e = cb.makeComputeCommandEncoder() else { return nil }
        e.setComputePipelineState(pipe)
        for (i, t) in texs.enumerated() { e.setTexture(t, index: i) }
        e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        e.endEncoding()
        if mips, !shared, let b = cb.makeBlitCommandEncoder() { texs.forEach { t in b.generateMipmaps(for: t.pixelFormat == .rgba8Unorm ? t.makeTextureView(pixelFormat: .rgba8Unorm_srgb) ?? t : t) }; b.endEncoding() }
        cb.commit(); if shared { cb.waitUntilCompleted() }
        return texs
    }

    /// SceneKit builds its reflections from an HDR image, not from a GPU texture.
    private static func image(_ t: MTLTexture) -> CGImage? {
        let row = t.width * 16
        var d = Data(count: row * t.height)
        d.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0) }
        guard let p = CGDataProvider(data: d as CFData), let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: t.width, height: t.height, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: row, space: cs, bitmapInfo: info, provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    static float h1(int2 p){ uint x=uint(p.x)*374761393u+uint(p.y)*668265263u; x=(x^(x>>13))*1274126177u; x^=x>>16; return float(x&0xffffffu)/16777215.0; }
    static float4 enc(float3 c){ c=saturate(c); return float4(select(1.055*pow(c,1/2.4)-.055,c*12.92,c<=.0031308),1); }
    static int2 wrap(int2 p,int2 m){ return ((p%m)+m)%m; }
    static float vn(float2 p,int2 per){ int2 i=int2(floor(p)); float2 f=fract(p); f=f*f*f*(f*(f*6-15)+10);
      float a=h1(wrap(i,per)),b=h1(wrap(i+int2(1,0),per)),c=h1(wrap(i+int2(0,1),per)),d=h1(wrap(i+int2(1,1),per));
      return mix(mix(a,b,f.x),mix(c,d,f.x),f.y); }
    static float fbm(float2 uv,int2 per,int oct){ float s=0,a=.5; for(int i=0;i<oct;i++){ s+=a*vn(uv*float2(per),per); per*=2; a*=.5; uv+=.37; } return s; }
    static float2 cell(float2 p,int2 per){ int2 i=int2(floor(p)); float2 f=fract(p); float d1=9,d2=9;
      for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){ int2 c=wrap(i+int2(x,y),per); float2 o=float2(x,y)+float2(h1(c),h1(c+71))-f; float d=dot(o,o); if(d<d1){d2=d1;d1=d;}else if(d<d2)d2=d; }
      return sqrt(float2(d1,d2)); }

    // Plaster: broad trowel passes over fine grit, with a cloudy limewash color.
    static float plasterH(float2 uv){
      float2 w=float2(fbm(uv,int2(3,3),4),fbm(uv+.5,int2(3,3),4))-.5;
      float2 q=uv+w*.16;
      float t=fbm(float2(q.x*.8+q.y*.2,q.y),int2(5,9),4);
      float ridge=1-abs(fbm(q,int2(6,8),3)*2-1);
      float grit=vn(uv*620,int2(620));
      float fine=fbm(uv,int2(90,90),3);
      float pit=smoothstep(.86,.97,vn(uv*150,int2(150)))*smoothstep(.45,.7,fbm(uv+.2,int2(6,6),3));
      return t*7.0+pow(ridge,5)*1.6+fine*.75+grit*.16-pit*.12; }
    kernel void plaster(texture2d<float,access::write> A [[texture(0)]],texture2d<float,access::write> N [[texture(1)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r; float e=1/r.x;
      float h=plasterH(uv),hx=plasterH(uv+float2(e,0)),hy=plasterH(uv+float2(0,e));
      float3 n=normalize(float3(r.x/2048.*-(hx-h)*1.5,r.x/2048.*(hy-h)*1.5,1));
      float2 w=float2(fbm(uv+.1,int2(4,4),4),fbm(uv+.7,int2(4,4),4))-.5;
      float c=fbm(uv+w*.3,int2(3,4),6), s=fbm(uv,int2(40,40),3);
      float3 a=mix(float3(.50,.375,.250),float3(.70,.565,.405),smoothstep(.25,.72,c));
      a*=.93+.14*s; a=mix(a,a*float3(.80,.74,.68),smoothstep(.55,.8,fbm(uv+.33,int2(2,3),5))*.6);
      A.write(enc(a),g); N.write(float4(n*.5+.5,1),g); }

    // Walnut: long grain along x, darker growth lines, open pores.
    static float2 walnutF(float2 uv){
      float2 p=float2(uv.x*2.0,uv.y); float warp=fbm(p*float2(.5,1),int2(6,3),4);
      float ring=uv.y*7+warp*4.2+.25*fbm(uv,int2(9,40),3);
      float band=.5+.5*sin(ring*6.2831); band=pow(band,1.7);
      float fib=fbm(uv,int2(24,420),3);
      float pore=smoothstep(.70,.86,vn(uv*float2(90,560),int2(90,560)));
      return float2(band*.62+fib*.5,pore); }
    kernel void walnut(texture2d<float,access::write> A [[texture(0)]],texture2d<float,access::write> N [[texture(1)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r;
      float2 f=walnutF(uv),fx=walnutF(uv+float2(1/r.x,0)),fy=walnutF(uv+float2(0,1/r.y));
      float h=f.x*.5-f.y*.7,hx=fx.x*.5-fx.y*.7,hy=fy.x*.5-fy.y*.7;
      float3 a=mix(float3(.036,.015,.007),float3(.175,.075,.032),smoothstep(.1,.95,f.x)); a*=1-.55*f.y;
      a*=.8+.4*fbm(uv+.3,int2(3,2),3);
      A.write(enc(a),g); N.write(float4(normalize(float3(r.x/2048.*-(hx-h)*.8,r.x/2048.*(hy-h)*.8,1))*.5+.5,1),g); }

    // Boards: walnut turned upright, in planks with a dark seam between them.
    static float2 boardF(float2 uv,thread float &tone){ float x=uv.x*7,b=floor(x),f=x-b; int id=int(b); tone=h1(int2(id,7));
      float shift=h1(int2(id,19)); float2 q=float2(uv.x,fract(uv.y+shift));
      float w=fbm(float2(q.y,q.x),int2(3,14),3)+.35*fbm(float2(q.y,q.x),int2(9,40),2);
      float arch=pow(abs(f-.5+(shift-.5)*.5),1.35)*4.5;                       // cathedral grain, straight at the edges
      float band=.5+.5*sin((arch+w*2.3+tone*5)*6.2831); band=pow(band,1.5);
      float fib=fbm(q,int2(560,9),3), pore=smoothstep(.72,.9,vn(q*float2(900,46),int2(900,46)));
      float seam=smoothstep(.0,.016,f)*smoothstep(1.,.984,f); return float2(band*.42+fib*.72-pore*.22,seam-pore*.10); }
    kernel void boards(texture2d<float,access::write> A [[texture(0)]],texture2d<float,access::write> N [[texture(1)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r; float t,u;
      float2 f=boardF(uv,t),fx=boardF(uv+float2(1/r.x,0),u),fy=boardF(uv+float2(0,1/r.y),u);
      float h=f.x*.35+f.y*3,hx=fx.x*.35+fx.y*3,hy=fy.x*.35+fy.y*3;
      float3 a=mix(float3(.070,.031,.015),float3(.235,.112,.052),smoothstep(.1,.95,f.x))*(.78+.44*t)*mix(.16,1.,saturate(f.y));
      A.write(enc(a),g); N.write(float4(normalize(float3(r.x/2048.*-(hx-h)*.9,r.x/2048.*(hy-h)*.9,1))*.5+.5,1),g); }

    // Baize: matted wool, brushed one way.
    static float baizeH(float2 uv){ return fbm(uv,int2(420,300),3)*.9+vn(uv*float2(900,640),int2(900,640))*.5+fbm(uv+.2,int2(26,18),4)*.8; }
    kernel void baize(texture2d<float,access::write> A [[texture(0)]],texture2d<float,access::write> N [[texture(1)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r; float e=1/r.x;
      float h=baizeH(uv),hx=baizeH(uv+float2(e,0)),hy=baizeH(uv+float2(0,e));
      float c=fbm(uv+.4,int2(3,4),5),k=fbm(uv,int2(300,240),2);
      float3 a=mix(float3(.040,.150,.088),float3(.085,.245,.150),smoothstep(.25,.75,c))*(.72+.5*k);
      A.write(enc(a),g); N.write(float4(normalize(float3(r.x/2048.*-(hx-h)*.7,r.x/2048.*(hy-h)*.7,1))*.5+.5,1),g); }

    // Brick: soft old bricks in running bond, limewashed and worn, so lettering in front of them stays calm.
    static float4 brickF(float2 uv){ float2 n=float2(10,28); float2 w=float2(fbm(uv,int2(40,40),3),fbm(uv+.5,int2(40,40),3))-.5;
      float2 p=(uv+w*.0045)*n; float row=floor(p.y); p.x+=.5*fmod(row,2.); float2 i=floor(p),f=fract(p);
      int2 id=wrap(int2(i),int2(10,28)); float2 d=min(f,1-f)*float2(100,35.7); float m=smoothstep(1.6,4.6,min(d.x,d.y));
      return float4(m,h1(id),h1(id+31),fbm(uv,int2(64,64),4)); }
    static float brickH(float2 uv){ float4 b=brickF(uv); return b.x*(5.5+b.y*1.6)+b.w*3.2+vn(uv*500,int2(500))*.35; }
    kernel void brick(texture2d<float,access::write> A [[texture(0)]],texture2d<float,access::write> N [[texture(1)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r; float e=1/r.x;
      float h=brickH(uv),hx=brickH(uv+float2(e,0)),hy=brickH(uv+float2(0,e)); float4 b=brickF(uv);
      float3 a=mix(float3(.235,.090,.052),float3(.41,.185,.110),b.y); a=mix(a,float3(.20,.095,.075),step(.86,b.z)*.7); a*=.72+.56*b.w;
      a=mix(float3(.36,.285,.21)*(.8+.4*b.w),a,b.x); a=mix(a,float3(.62,.50,.38),smoothstep(.55,.85,fbm(uv+.2,int2(5,5),5))*.45);
      A.write(enc(a),g); N.write(float4(normalize(float3(r.x/2048.*-(hx-h)*.8,r.x/2048.*(hy-h)*.8,1))*.5+.5,1),g); }

    // Leather: pebbled grain with fine creases. Color map is a grey multiplier.
    static float leatherH(float2 uv){ float2 w=float2(fbm(uv,int2(12,12),3),fbm(uv+.4,int2(12,12),3))-.5;
      float2 c=cell((uv+w*.03)*46,int2(46)); float2 d=cell((uv+w*.02)*110,int2(110));
      return smoothstep(0.,.34,c.y-c.x)*1.0+smoothstep(0.,.4,d.y-d.x)*.35+fbm(uv,int2(200,200),2)*.3; }
    kernel void leather(texture2d<float,access::write> A [[texture(0)]],texture2d<float,access::write> N [[texture(1)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r; float e=1/r.x;
      float h=leatherH(uv),hx=leatherH(uv+float2(e,0)),hy=leatherH(uv+float2(0,e));
      float a=(.74+.26*saturate(h*.8))*(.82+.32*fbm(uv,int2(3,3),4));
      A.write(enc(float3(a)),g); N.write(float4(normalize(float3(r.x/1024.*-(hx-h)*1.6,r.x/1024.*(hy-h)*1.6,1))*.5+.5,1),g); }

    // The lobby at dusk as the metal sees it: shaded lamps, a tall window, shelves and a warm ceiling.
    static float box(float2 p,float2 c,float2 s,float soft){ float2 d=abs(p-c)-s; return 1-smoothstep(0.,soft,length(max(d,0.))+min(max(d.x,d.y),0.)); }
    kernel void room(texture2d<float,access::write> A [[texture(0)]],uint2 g [[thread_position_in_grid]]){
      float2 r=float2(A.get_width(),A.get_height()),uv=(float2(g)+.5)/r;
      float az=(uv.x-.25)*360,el=(.5-uv.y)*180; float2 p=float2(az,el);
      float3 c=mix(float3(.045,.028,.018),float3(.32,.22,.14),smoothstep(-50.,70.,el));
      c+=float3(.60,.40,.24)*exp(-pow((el-2)/26,2))*(.35+.65*vn(float2(az*.09+40,3),int2(400,9)));
      float shelf=step(.80,fract(el/13.+.1))*smoothstep(-30.,-20.,el)*smoothstep(46.,36.,el); c*=1-.65*shelf;
      float post=step(.93,fract(az/38.+.3))*smoothstep(-40.,-30.,el)*smoothstep(50.,40.,el); c*=1-.7*post;
      LAMPS
      A.write(float4(c,1),g); }
    """.replacingOccurrences(of: "LAMPS", with: """
    for(int k=-1;k<=2;k++){ float2 q=p+float2(360*k,0);
        c+=float3(15,9.6,5.2)*box(q,float2(-52,40),float2(17,11),7);
        c+=float3(6.5,3.7,1.8)*box(q,float2(58,20),float2(7,6),5);
        c+=float3(5,2.8,1.3)*box(q,float2(-128,12),float2(8,7),6);
        c+=float3(1.15,1.55,2.3)*(box(q,float2(98,16),float2(9,34),3)+box(q,float2(120,16),float2(9,34),3));
        c+=float3(2.2,1.45,.85)*box(q,float2(8,78),float2(40,8),16);
        c+=float3(1.5,.9,.5)*box(q,float2(-8,-2),float2(5,16),4); }
    """)
}
