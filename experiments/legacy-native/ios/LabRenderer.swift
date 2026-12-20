import MetalKit
import simd

/// Uses the Metal depth, queue and projection setup from the original Horizon
/// proof. The first-person camera and packed exposed faces come from Rust.
final class LabRenderer: NSObject, MTKViewDelegate {
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let actorPipeline: MTLRenderPipelineState
  private let depth: MTLDepthStencilState
  private let tiles: MTLTexture
  private var previousPosition: SIMD2<Float>?
  private var walked: Float = 0
  var footstep: ((UInt8) -> Void)?
  private struct ChunkGeometry {
    let origin: SIMD2<Int32>
    let buffer: MTLBuffer
  }
  private var geometry: [ChunkGeometry]
  private let game: LabSession
  private let settings: LabSettings
  private var renderedRevision: UInt64 = 0
  private var lastTime: CFTimeInterval?
  var move = SIMD2<Float>.zero
  var look = SIMD2<Float>.zero
  var jump = false

  init(canvas: MTKView, game: LabSession, settings: LabSettings, pack: LabResourcePack?) throws {
    guard let device = canvas.device, let queue = device.makeCommandQueue() else {
      throw LabFailure.metal
    }
    self.game = game
    self.settings = settings
    self.queue = queue
    self.tiles = try Self.texture(device, pack)
    self.renderedRevision = game.revision
    let library = try device.makeLibrary(source: Self.shaders, options: nil)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "labVertex")
    descriptor.fragmentFunction = library.makeFunction(name: "labFragment")
    descriptor.colorAttachments[0].pixelFormat = canvas.colorPixelFormat
    descriptor.depthAttachmentPixelFormat = canvas.depthStencilPixelFormat
    pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    descriptor.vertexFunction = library.makeFunction(name: "labActor")
    actorPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    let test = MTLDepthStencilDescriptor()
    test.depthCompareFunction = .less
    test.isDepthWriteEnabled = true
    guard let depth = device.makeDepthStencilState(descriptor: test) else { throw LabFailure.metal }
    self.depth = depth
    geometry = try Self.buffer(game, device: device)
    super.init()
  }

  static func texture(_ device: MTLDevice, _ pack: LabResourcePack?) throws -> MTLTexture {
    let side = pack?.side ?? 1
    let layers = pack?.layers ?? 1
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: false)
    desc.textureType = .type2DArray
    desc.arrayLength = layers
    desc.storageMode = .shared
    desc.usage = .shaderRead
    let rgba = pack?.pixels ?? Data(repeating: 255, count: 4)
    let stride = side * side * 4
    guard let texture = device.makeTexture(descriptor: desc), rgba.count == stride * layers
    else { throw LabFailure.metal }
    try rgba.withUnsafeBytes { bytes in
      guard let start = bytes.baseAddress else { throw LabFailure.metal }
      let region = MTLRegionMake2D(0, 0, side, side)
      for slice in 0..<layers {
        texture.replace(
          region: region, mipmapLevel: 0, slice: slice,
          withBytes: start.advanced(by: slice * stride), bytesPerRow: 4 * side,
          bytesPerImage: stride)
      }
    }
    return texture
  }

  private static func buffer(_ game: LabSession, device: MTLDevice) throws -> [ChunkGeometry] {
    try game.chunkMeshes().map { chunk in
      try chunk.data.withUnsafeBytes { bytes in
        guard let start = bytes.baseAddress,
          let buffer = device.makeBuffer(bytes:start,length:bytes.count,options:.storageModeShared)
        else { throw LabFailure.mesh }
        return ChunkGeometry(origin:chunk.origin,buffer:buffer)
      }
    }
  }

  func rebuild() throws {
    geometry = try Self.buffer(game, device: queue.device)
    renderedRevision = game.revision
  }

  func resetInput() {
    move = .zero
    look = .zero
    jump = false
    lastTime = nil
    previousPosition = nil
    walked = 0
  }

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    if renderedRevision != game.revision {
      do { try rebuild() } catch {
        view.isPaused = true
        return
      }
    }
    let now = CACurrentMediaTime()
    let seconds = lastTime.map { Float(now - $0) } ?? (1 / Float(settings.fps))
    lastTime = now
    game.step(seconds: seconds, move: move, look: look, jump: jump)
    look = .zero
    jump = false
    let size = view.drawableSize
    guard size.width > 0, size.height > 0, let pass = view.currentRenderPassDescriptor,
      let drawable = view.currentDrawable, let command = queue.makeCommandBuffer(),
      let encoder = command.makeRenderCommandEncoder(descriptor: pass)
    else { return }
    let camera = game.camera()
    let horizontal = SIMD2<Float>(camera.eye.x, camera.eye.z)
    if let previousPosition, let footstep {
      let delta = simd_distance(horizontal, previousPosition)
      if delta > 0.001, delta < 1, game.ground != 0 {
        walked += delta
        if walked >= 1.65 {
          walked -= 1.65
          footstep(game.ground)
        }
      }
    }
    previousPosition = horizontal
    let aspect = Float(size.width / size.height)
    let near: Float = 0.06
    let far = settings.drawDistance
    let f: Float = 1 / tan(settings.verticalFOV / 2)
    let z = far / (near - far)
    let projection = simd_float4x4(
      columns: (
        .init(f / aspect, 0, 0, 0), .init(0, f, 0, 0),
        .init(0, 0, z, -1), .init(0, 0, z * near, 0)
      ))
    let anchorX = floor(Double(camera.eye.x) / 16) * 16
    let anchorZ = floor(Double(camera.eye.z) / 16) * 16
    let eye = SIMD3<Float>(
      Float(Double(camera.eye.x) - anchorX), camera.eye.y,
      Float(Double(camera.eye.z) - anchorZ))
    var matrix = projection * Self.look(eye: eye, direction: camera.direction)
    var lighting = SIMD4<Float>(
      settings.brightness, settings.drawDistance, settings.fog ? 1 : 0, settings.sky ? 1 : 0)
    encoder.setRenderPipelineState(pipeline)
    encoder.setDepthStencilState(depth)
    encoder.setVertexBytes(&matrix, length: MemoryLayout<simd_float4x4>.stride, index: 1)
    encoder.setFragmentTexture(tiles, index: 0)
    encoder.setFragmentBytes(&lighting, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
    for chunk in geometry {
      var origin = SIMD2<Float>(
        Float(Double(chunk.origin.x) - anchorX), Float(Double(chunk.origin.y) - anchorZ))
      encoder.setVertexBuffer(chunk.buffer, offset:0,index:0)
      encoder.setVertexBytes(&origin,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
      encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:chunk.buffer.length / 8)
    }
    var instances = game.instances(fullScene:true)
    for i in stride(from:0,to:instances.count,by:12) where i + 2 < instances.count {
      instances[i] = Float(Double(instances[i]) - anchorX)
      instances[i + 2] = Float(Double(instances[i + 2]) - anchorZ)
    }
    if !instances.isEmpty {
      encoder.setRenderPipelineState(actorPipeline)
      instances.withUnsafeBufferPointer { buffer in
        if let source = buffer.baseAddress {
          encoder.setVertexBytes(
            source, length: buffer.count * MemoryLayout<Float>.stride, index: 0)
          encoder.drawPrimitives(
            type: .triangle, vertexStart: 0, vertexCount: 36, instanceCount: buffer.count / 12)
        }
      }
    }
    encoder.endEncoding()
    command.present(drawable)
    command.commit()
  }

  static func look(eye: SIMD3<Float>, direction: SIMD3<Float>) -> simd_float4x4 {
    let z = simd_normalize(-direction)
    let x = simd_normalize(simd_cross(.init(0, 1, 0), z))
    let y = simd_cross(z, x)
    return simd_float4x4(
      columns: (
        .init(x.x, y.x, z.x, 0), .init(x.y, y.y, z.y, 0), .init(x.z, y.z, z.z, 0),
        .init(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1)
      ))
  }

  static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct Varying {
        float4 position [[position]]; float3 color; float depth; float2 uv; uint layer [[flat]];
    };
    constant float2 labUV[6] = {
        float2(1,1),float2(1,0),float2(0,0),float2(1,1),float2(0,0),float2(0,1)
    };
    vertex Varying labVertex(uint i [[vertex_id]], const device uint2 *mesh [[buffer(0)]],
                             constant float4x4 &vp [[buffer(1)]],
                             constant float2 &origin [[buffer(2)]]) {
        uint p = mesh[i].x, c = mesh[i].y;
        float3 world = float3(float(p & 255u) + origin.x, float((p >> 16u) & 511u),
                              float((p >> 8u) & 255u) + origin.y);
        float4 clip = vp * float4(world,1.0);
        float3 tint = float3(c & 255u,(c >> 8u) & 255u,(c >> 16u) & 255u)/255.0;
        return {clip,tint,clip.w,labUV[i%6],(c >> 24u) | ((p >> 25u) << 8u)};
    }
    struct ActorBox { float4 centre; float4 halfSize; float4 color; };
    constant uint boxIndices[36] = {
        1,3,7,1,7,5, 4,6,2,4,2,0, 6,7,3,6,3,2,
        0,1,5,0,5,4, 5,7,6,5,6,4, 0,2,3,0,3,1
    };
    constant float boxShade[6] = {0.83,0.70,1.0,0.55,0.93,0.75};
    vertex Varying labActor(uint i [[vertex_id]],uint instanceID [[instance_id]],
                            constant ActorBox *boxes [[buffer(0)]],constant float4x4 &vp [[buffer(1)]]) {
        ActorBox box = boxes[instanceID];
        uint k = boxIndices[i];
        float3 v=(float3(k&1u,(k>>1)&1u,(k>>2)&1u)*2.0-1.0)*box.halfSize.xyz;
        float c=cos(box.halfSize.w),s=sin(box.halfSize.w);
        v.xy=float2(c*v.x-s*v.y,s*v.x+c*v.y);
        c=cos(box.centre.w); s=sin(box.centre.w);
        v.xz=float2(c*v.x+s*v.z,c*v.z-s*v.x);
        float4 clip=vp*float4(box.centre.xyz+v,1.0);
        return {clip,box.color.rgb*boxShade[i/6],clip.w,float2(0.5),0u};
    }
    fragment float4 labFragment(Varying in [[stage_in]],constant float4 &light [[buffer(0)]],
                                texture2d_array<float> tiles [[texture(0)]]) {
        constexpr sampler pixels(coord::normalized, address::clamp_to_edge, filter::nearest);
        float4 texel = tiles.sample(pixels,in.uv,in.layer);
        if (texel.a < 0.5) discard_fragment();
        float haze = light.z*smoothstep(light.y*0.52,light.y,in.depth);
        float3 sky = mix(float3(0.14,0.16,0.2),float3(0.55,0.78,0.94),light.w);
        return float4(mix(in.color*texel.rgb*light.x,sky,haze),1.0);
    }
    """
}
