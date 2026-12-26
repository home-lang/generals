// Native Apple Silicon Metal 3D Renderer for C&C Generals: Zero Hour (SAGE Port)
// Follows TheSuperHackers/GeneralsGameCode centralized Renderer state routing:
//   - Unified depth-buffered 3D pipelines (Terrain + Skinned/Hierarchical W3D + 3D FX/Lines + 2D ControlBar UI)
//   - Native hardware BC1/BC2/BC3 (DXT1/3/5) DDS & RGBA8 TGA GPU texture upload with full mip chains
//   - Retina HiDPI drawable & Depth32Float auto-resize

#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>

#define MAX_GPU_TEXTURES 2048
#define MAX_GPU_MESHES   8192
#define MAX_FX3D_VERTS   65536
#define MAX_HUD2D_VERTS  65536
#define NUM_RING_FRAMES  3

typedef struct {
    float pos[3];
    float normal[3];
    float uv[2];
    uint16_t bone_index;
    uint16_t _pad;
} MetalVertex3D;

typedef struct {
    float pos[3];
    float color[4];
} MetalFx3DVertex;

typedef struct {
    float pos[2];
    float uv[2];
    float color[4];
} MetalHud2DVertex;

typedef struct {
    float view_proj[16];
    float model[16];
    float light_vp[16];
    float sun_dir[4];
    float sun_diffuse[4];
    float sun_ambient[4];
    float house_color[4];
    float flash_tint[4]; // xyz = color, w = blend strength (SuperHackers decoupled flash)
    float camera_pos[4]; // xyz = camera eye, w = alpha_mult (1.0 normal, 0.42 stealth cloak)
    float world_bounds[4]; // xy = map world width/height, z = fog_enabled (0 or 1), w = shadow_enabled (0 or 1)
} MetalUniforms3D;

typedef struct {
    id<MTLBuffer> vbuf;
    id<MTLBuffer> ibuf;
    uint32_t index_count;
} GpuMeshSlot;

typedef struct {
    void *device;
    void *queue;
    void *layer;
    void *depth_tex;
    void *depth_state_opaque;
    void *depth_state_readonly;
    void *pipeline_w3d;
    void *pipeline_terrain;
    void *pipeline_fx3d;
    void *pipeline_hud2d;
    void *sampler_repeat;
    void *sampler_clamp;
    uint32_t drawable_w;
    uint32_t drawable_h;
    float logical_w;
    float logical_h;
    bool in_frame;
} Metal3DRenderer;

static id<MTLTexture> g_textures[MAX_GPU_TEXTURES];
static uint32_t g_nextTexId = 1; // 0 = default white 1x1
static GpuMeshSlot g_meshes[MAX_GPU_MESHES];
static uint32_t g_nextMeshId = 1;

static id<CAMetalDrawable> g_curDrawable = nil;
static id<MTLCommandBuffer> g_curCmdBuf = nil;
static id<MTLRenderCommandEncoder> g_curEncoder = nil;
static id<MTLTexture> g_shadowTex = nil;
static id<MTLRenderPipelineState> g_pipeShadow = nil;
static id<MTLSamplerState> g_sampShadow = nil;
static float g_frameLightVP[16];
static bool g_shadowReady = false;

static id<MTLBuffer> g_fx3dBufs[NUM_RING_FRAMES];
static uint32_t g_fx3dCount = 0;
static id<MTLBuffer> g_hud2dBufs[NUM_RING_FRAMES];
static uint32_t g_hud2dCount = 0;
static uint32_t g_frameRing = 0;
static float g_frameViewProj[16];
static float g_frameSunDir[4] = { -0.45f, -0.55f, 0.70f, 0.0f };
static float g_frameSunDiff[4] = { 0.96f, 0.91f, 0.80f, 1.0f };
static float g_frameSunAmb[4] = { 0.42f, 0.41f, 0.39f, 1.0f };
static float g_frameCamPos[4] = { 0, 0, 300, 1 };
static float g_frameWorldBounds[4] = { 3100.0f, 3100.0f, 0.0f, 0.0f };
static uint32_t g_frameFogTexId = 0;

static NSString *const kShaders3DSource = @R"(
#include <metal_stdlib>
using namespace metal;

struct Vertex3D {
    float3 pos;
    float3 normal;
    float2 uv;
    ushort bone_index;
    ushort _pad;
};

struct Uniforms3D {
    float4x4 view_proj;
    float4x4 model;
    float4x4 light_vp;
    float4 sun_dir;
    float4 sun_diffuse;
    float4 sun_ambient;
    float4 house_color;
    float4 flash_tint;
    float4 camera_pos;
    float4 world_bounds;
};

struct ShadowUniforms {
    float4x4 light_vp;
    float4x4 model;
};

struct V3DOut {
    float4 clip_pos [[position]];
    float3 world_pos;
    float3 world_normal;
    float2 uv;
    float4 shadow_pos;
};

vertex float4 vert_shadow(uint vid [[vertex_id]],
                          const device Vertex3D *verts [[buffer(0)]],
                          constant ShadowUniforms &su [[buffer(1)]]) {
    float4 wp = su.model * float4(verts[vid].pos, 1.0);
    return su.light_vp * wp;
}

static inline float sample_shadow_pcf(depth2d<float> smap, sampler ssamp, float4 shadow_pos) {
    float3 proj = shadow_pos.xyz / max(shadow_pos.w, 0.0001);
    float2 uv = float2(proj.x * 0.5 + 0.5, 0.5 - proj.y * 0.5);
    if (uv.x <= 0.01 || uv.x >= 0.99 || uv.y <= 0.01 || uv.y >= 0.99 || proj.z <= 0.0 || proj.z >= 1.0) {
        return 1.0;
    }
    float bias = 0.0018;
    float depth = proj.z - bias;
    float2 texel = float2(1.0 / 2048.0);
    float sum = 0.0;
    for (int oy = -1; oy <= 1; oy++) {
        for (int ox = -1; ox <= 1; ox++) {
            sum += smap.sample_compare(ssamp, uv + float2(ox, oy) * texel, depth);
        }
    }
    return mix(0.46, 1.0, sum / 9.0);
}

vertex V3DOut vert_w3d(uint vid [[vertex_id]],
                       const device Vertex3D *verts [[buffer(0)]],
                       constant Uniforms3D &u [[buffer(1)]]) {
    V3DOut o;
    float4 wp = u.model * float4(verts[vid].pos, 1.0);
    o.world_pos = wp.xyz;
    o.clip_pos = u.view_proj * wp;
    float3x3 nm = float3x3(u.model[0].xyz, u.model[1].xyz, u.model[2].xyz);
    o.world_normal = normalize(nm * verts[vid].normal);
    o.uv = verts[vid].uv;
    o.shadow_pos = u.light_vp * wp;
    return o;
}

fragment float4 frag_w3d(V3DOut in [[stage_in]],
                         constant Uniforms3D &u [[buffer(1)]],
                         texture2d<float> tex [[texture(0)]],
                         depth2d<float> shadow_map [[texture(2)]],
                         sampler samp [[sampler(0)]],
                         sampler shadow_samp [[sampler(2)]]) {
    float4 base = tex.sample(samp, in.uv);
    if (base.a < 0.35) discard_fragment();

    // Housecolor tinting (u.house_color.a > 0 blends player color cleanly)
    float3 albedo = mix(base.rgb, base.rgb * u.house_color.rgb * 1.45, u.house_color.a);

    float3 N = normalize(in.world_normal);
    float3 L = normalize(u.sun_dir.xyz);
    float ndotl = max(dot(N, L), 0.0);
    float sh = (u.world_bounds.w > 0.5) ? sample_shadow_pcf(shadow_map, shadow_samp, in.shadow_pos) : 1.0;
    float hemi = 0.85 + 0.15 * clamp(N.z, -1.0, 1.0);
    float3 lit = albedo * (u.sun_ambient.rgb * hemi + u.sun_diffuse.rgb * ndotl * sh);

    // Subtle specular sheen + Fresnel rim lighting so metallic tanks/structures pop cleanly against terrain
    float3 V = normalize(u.camera_pos.xyz - in.world_pos);
    float3 H = normalize(L + V);
    float spec = pow(max(dot(N, H), 0.0), 28.0) * 0.22 * sh;
    float rim = pow(1.0 - max(dot(N, V), 0.0), 3.0) * 0.14;
    lit += u.sun_diffuse.rgb * spec + u.sun_ambient.rgb * rim;

    // SuperHackers decoupled flash tint (guaranteed clean restoration when w == 0)
    lit = mix(lit, u.flash_tint.rgb, u.flash_tint.w);

    // Dynamic GlobalLighting-driven atmospheric distance haze (adapts to desert, winter, and night maps!)
    float dist = length(u.camera_pos.xyz - in.world_pos);
    float fog = clamp((dist - 1150.0) / 2500.0, 0.0, 0.44);
    float3 haze = mix(u.sun_ambient.rgb * 1.18, u.sun_diffuse.rgb * 0.86, 0.52);
    return float4(mix(lit, haze, fog), base.a * u.camera_pos.w);
}

fragment float4 frag_terrain(V3DOut in [[stage_in]],
                             constant Uniforms3D &u [[buffer(1)]],
                             texture2d<float> tex [[texture(0)]],
                             texture2d<float> fog_tex [[texture(1)]],
                             depth2d<float> shadow_map [[texture(2)]],
                             sampler samp [[sampler(0)]],
                             sampler fog_samp [[sampler(1)]],
                             sampler shadow_samp [[sampler(2)]]) {
    float4 base = tex.sample(samp, in.uv);
    float3 N = normalize(in.world_normal);
    float3 L = normalize(u.sun_dir.xyz);
    float ndotl = max(dot(N, L), 0.0);
    float sh = (u.world_bounds.w > 0.5) ? sample_shadow_pcf(shadow_map, shadow_samp, in.shadow_pos) : 1.0;

    // Enhance steep cliff contrast & elevation warmth (authentic Generals desert/alpine look)
    float slope = clamp(1.0 - N.z, 0.0, 1.0);
    float3 cliff_tint = mix(float3(1.0, 1.0, 1.0), float3(0.70, 0.64, 0.58), smoothstep(0.18, 0.55, slope));
    float3 albedo = base.rgb * cliff_tint * u.house_color.rgb;
    float3 lit = albedo * (u.sun_ambient.rgb * 0.92 + u.sun_diffuse.rgb * (0.18 + 0.90 * ndotl) * sh);

    // Real bilinear-smoothed 3D Fog of War & Shroud projection on terrain!
    if (u.world_bounds.z > 0.5) {
        float2 fog_uv = clamp(in.world_pos.xy / max(u.world_bounds.xy, float2(1.0)), float2(0.0), float2(1.0));
        float vis = fog_tex.sample(fog_samp, fog_uv).r;
        lit *= mix(0.14, 1.0, vis);
    }

    float dist = length(u.camera_pos.xyz - in.world_pos);
    float fog = clamp((dist - 1250.0) / 2700.0, 0.0, 0.46);
    float3 haze = mix(u.sun_ambient.rgb * 1.18, u.sun_diffuse.rgb * 0.86, 0.52);
    return float4(mix(lit, haze, fog), 1.0);
}

struct Fx3DVertex {
    float3 pos;
    float4 color;
};

struct Fx3DOut {
    float4 clip_pos [[position]];
    float4 color;
};

vertex Fx3DOut vert_fx3d(uint vid [[vertex_id]],
                         const device Fx3DVertex *verts [[buffer(0)]],
                         constant float4x4 &vp [[buffer(1)]]) {
    Fx3DOut o;
    o.clip_pos = vp * float4(verts[vid].pos, 1.0);
    o.color = verts[vid].color;
    return o;
}

fragment float4 frag_fx3d(Fx3DOut in [[stage_in]]) {
    return in.color;
}

struct Hud2DVertex {
    float2 pos;
    float2 uv;
    float4 color;
};

struct Hud2DOut {
    float4 clip_pos [[position]];
    float2 uv;
    float4 color;
};

vertex Hud2DOut vert_hud2d(uint vid [[vertex_id]],
                           const device Hud2DVertex *verts [[buffer(0)]],
                           constant float2 &viewport [[buffer(1)]]) {
    Hud2DOut o;
    float2 p = verts[vid].pos;
    float2 ndc = float2((p.x / viewport.x) * 2.0 - 1.0, 1.0 - (p.y / viewport.y) * 2.0);
    o.clip_pos = float4(ndc, 0.0, 1.0);
    o.uv = verts[vid].uv;
    o.color = verts[vid].color;
    return o;
}

fragment float4 frag_hud2d(Hud2DOut in [[stage_in]],
                           texture2d<float> tex [[texture(0)]],
                           sampler samp [[sampler(0)]]) {
    return tex.sample(samp, in.uv) * in.color;
}
)";

static void ensureDepthTexture(Metal3DRenderer *r, uint32_t w, uint32_t h) {
    if (w == 0 || h == 0) return;
    if (r->depth_tex && r->drawable_w == w && r->drawable_h == h) return;
    if (r->depth_tex) {
        CFRelease(r->depth_tex);
        r->depth_tex = NULL;
    }
    id<MTLDevice> dev = (__bridge id<MTLDevice>)r->device;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
                                                                                    width:w
                                                                                   height:h
                                                                                mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> dt = [dev newTextureWithDescriptor:desc];
    r->depth_tex = (__bridge_retained void *)dt;
    r->drawable_w = w;
    r->drawable_h = h;
}

Metal3DRenderer metal3d_create(void *ns_window) {
    Metal3DRenderer r = {0};
    @autoreleasepool {
        NSWindow *win = (__bridge NSWindow *)ns_window;
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        if (!dev) return r;
        id<MTLCommandQueue> queue = [dev newCommandQueue];
        if (!queue) return r;

        CAMetalLayer *layer = [CAMetalLayer layer];
        layer.device = dev;
        layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        layer.framebufferOnly = YES;

        NSView *cv = [win contentView];
        [cv setWantsLayer:YES];
        [cv setLayer:layer];
        CGFloat scale = [[NSScreen mainScreen] backingScaleFactor];
        NSRect bounds = [cv bounds];
        layer.frame = bounds;
        layer.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        layer.contentsScale = scale;
        layer.drawableSize = CGSizeMake(bounds.size.width * scale, bounds.size.height * scale);

        NSError *err = nil;
        id<MTLLibrary> lib = [dev newLibraryWithSource:kShaders3DSource options:nil error:&err];
        if (!lib) {
            NSLog(@"Metal3D shader compile error: %@", err);
            return r;
        }

        // Depth-stencil states
        MTLDepthStencilDescriptor *dsOpaque = [[MTLDepthStencilDescriptor alloc] init];
        dsOpaque.depthCompareFunction = MTLCompareFunctionLessEqual;
        dsOpaque.depthWriteEnabled = YES;
        id<MTLDepthStencilState> depthOpaque = [dev newDepthStencilStateWithDescriptor:dsOpaque];

        MTLDepthStencilDescriptor *dsReadOnly = [[MTLDepthStencilDescriptor alloc] init];
        dsReadOnly.depthCompareFunction = MTLCompareFunctionLessEqual;
        dsReadOnly.depthWriteEnabled = NO;
        id<MTLDepthStencilState> depthReadOnly = [dev newDepthStencilStateWithDescriptor:dsReadOnly];

        // W3D 3D Pipeline
        MTLRenderPipelineDescriptor *pW3d = [[MTLRenderPipelineDescriptor alloc] init];
        pW3d.vertexFunction = [lib newFunctionWithName:@"vert_w3d"];
        pW3d.fragmentFunction = [lib newFunctionWithName:@"frag_w3d"];
        pW3d.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        pW3d.colorAttachments[0].blendingEnabled = YES;
        pW3d.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        pW3d.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pW3d.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        pW3d.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pW3d.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        id<MTLRenderPipelineState> pipeW3d = [dev newRenderPipelineStateWithDescriptor:pW3d error:&err];

        // Terrain 3D Pipeline
        MTLRenderPipelineDescriptor *pTerr = [[MTLRenderPipelineDescriptor alloc] init];
        pTerr.vertexFunction = [lib newFunctionWithName:@"vert_w3d"];
        pTerr.fragmentFunction = [lib newFunctionWithName:@"frag_terrain"];
        pTerr.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        pTerr.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        id<MTLRenderPipelineState> pipeTerr = [dev newRenderPipelineStateWithDescriptor:pTerr error:&err];

        // 3D FX / Lines / Selection Rings / Water Pipeline
        MTLRenderPipelineDescriptor *pFx = [[MTLRenderPipelineDescriptor alloc] init];
        pFx.vertexFunction = [lib newFunctionWithName:@"vert_fx3d"];
        pFx.fragmentFunction = [lib newFunctionWithName:@"frag_fx3d"];
        pFx.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        pFx.colorAttachments[0].blendingEnabled = YES;
        pFx.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        pFx.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pFx.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        id<MTLRenderPipelineState> pipeFx = [dev newRenderPipelineStateWithDescriptor:pFx error:&err];

        // 2D HUD Overlay Pipeline
        MTLRenderPipelineDescriptor *pHud = [[MTLRenderPipelineDescriptor alloc] init];
        pHud.vertexFunction = [lib newFunctionWithName:@"vert_hud2d"];
        pHud.fragmentFunction = [lib newFunctionWithName:@"frag_hud2d"];
        pHud.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        pHud.colorAttachments[0].blendingEnabled = YES;
        pHud.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        pHud.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pHud.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        id<MTLRenderPipelineState> pipeHud = [dev newRenderPipelineStateWithDescriptor:pHud error:&err];

        // Samplers (anisotropic + mipmap linear)
        MTLSamplerDescriptor *sdRep = [[MTLSamplerDescriptor alloc] init];
        sdRep.minFilter = MTLSamplerMinMagFilterLinear;
        sdRep.magFilter = MTLSamplerMinMagFilterLinear;
        sdRep.mipFilter = MTLSamplerMipFilterLinear;
        sdRep.maxAnisotropy = 8;
        sdRep.sAddressMode = MTLSamplerAddressModeRepeat;
        sdRep.tAddressMode = MTLSamplerAddressModeRepeat;
        id<MTLSamplerState> sampRep = [dev newSamplerStateWithDescriptor:sdRep];

        MTLSamplerDescriptor *sdClamp = [[MTLSamplerDescriptor alloc] init];
        sdClamp.minFilter = MTLSamplerMinMagFilterLinear;
        sdClamp.magFilter = MTLSamplerMinMagFilterLinear;
        sdClamp.mipFilter = MTLSamplerMipFilterLinear;
        sdClamp.sAddressMode = MTLSamplerAddressModeClampToEdge;
        sdClamp.tAddressMode = MTLSamplerAddressModeClampToEdge;
        id<MTLSamplerState> sampClamp = [dev newSamplerStateWithDescriptor:sdClamp];

        // 2048x2048 Directional Sun Shadow Map Texture + Depth-Only Pipeline + PCF Compare Sampler
        MTLTextureDescriptor *shDesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
                                                                                          width:2048 height:2048 mipmapped:NO];
        shDesc.storageMode = MTLStorageModePrivate;
        shDesc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        g_shadowTex = [dev newTextureWithDescriptor:shDesc];

        MTLRenderPipelineDescriptor *pShadow = [[MTLRenderPipelineDescriptor alloc] init];
        pShadow.vertexFunction = [lib newFunctionWithName:@"vert_shadow"];
        pShadow.fragmentFunction = nil;
        pShadow.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        g_pipeShadow = [dev newRenderPipelineStateWithDescriptor:pShadow error:&err];

        MTLSamplerDescriptor *sdShadow = [[MTLSamplerDescriptor alloc] init];
        sdShadow.minFilter = MTLSamplerMinMagFilterLinear;
        sdShadow.magFilter = MTLSamplerMinMagFilterLinear;
        sdShadow.compareFunction = MTLCompareFunctionLessEqual;
        sdShadow.sAddressMode = MTLSamplerAddressModeClampToEdge;
        sdShadow.tAddressMode = MTLSamplerAddressModeClampToEdge;
        g_sampShadow = [dev newSamplerStateWithDescriptor:sdShadow];

        // Default white 1x1 texture at slot 0
        MTLTextureDescriptor *wd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                      width:1 height:1 mipmapped:NO];
        id<MTLTexture> whiteTex = [dev newTextureWithDescriptor:wd];
        uint8_t whitePx[4] = { 255, 255, 255, 255 };
        [whiteTex replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:whitePx bytesPerRow:4];
        g_textures[0] = whiteTex;
        g_nextTexId = 1;
        g_nextMeshId = 1;

        for (int i = 0; i < NUM_RING_FRAMES; i++) {
            g_fx3dBufs[i] = [dev newBufferWithLength:MAX_FX3D_VERTS * sizeof(MetalFx3DVertex) options:MTLResourceStorageModeShared];
            g_hud2dBufs[i] = [dev newBufferWithLength:MAX_HUD2D_VERTS * sizeof(MetalHud2DVertex) options:MTLResourceStorageModeShared];
        }

        r.device = (__bridge_retained void *)dev;
        r.queue = (__bridge_retained void *)queue;
        r.layer = (__bridge_retained void *)layer;
        r.depth_state_opaque = (__bridge_retained void *)depthOpaque;
        r.depth_state_readonly = (__bridge_retained void *)depthReadOnly;
        r.pipeline_w3d = (__bridge_retained void *)pipeW3d;
        r.pipeline_terrain = (__bridge_retained void *)pipeTerr;
        r.pipeline_fx3d = (__bridge_retained void *)pipeFx;
        r.pipeline_hud2d = (__bridge_retained void *)pipeHud;
        r.sampler_repeat = (__bridge_retained void *)sampRep;
        r.sampler_clamp = (__bridge_retained void *)sampClamp;
        r.logical_w = (float)bounds.size.width;
        r.logical_h = (float)bounds.size.height;
        ensureDepthTexture(&r, (uint32_t)layer.drawableSize.width, (uint32_t)layer.drawableSize.height);
    }
    return r;
}

uint32_t metal3d_upload_texture(Metal3DRenderer *r, uint32_t width, uint32_t height,
                                uint32_t mip_count, uint32_t format_id,
                                const uint8_t *pixels, uint32_t byte_len) {
    if (!r || !r->device || !pixels || width == 0 || height == 0 || g_nextTexId >= MAX_GPU_TEXTURES) return 0;
    @autoreleasepool {
        id<MTLDevice> dev = (__bridge id<MTLDevice>)r->device;
        MTLPixelFormat mtlFmt = MTLPixelFormatRGBA8Unorm;
        uint32_t blockBytes = 0;
        if (format_id == 1) { mtlFmt = MTLPixelFormatBC1_RGBA; blockBytes = 8; }
        else if (format_id == 2) { mtlFmt = MTLPixelFormatBC2_RGBA; blockBytes = 16; }
        else if (format_id == 3) { mtlFmt = MTLPixelFormatBC3_RGBA; blockBytes = 16; }

        // Clamp mip_count so every uploaded level stays within byte_len
        uint32_t validMips = 1;
        if (mip_count > 1 && blockBytes > 0) {
            uint32_t off = 0, mw = width, mh = height;
            validMips = 0;
            for (uint32_t m = 0; m < mip_count; m++) {
                uint32_t bx = (mw + 3) / 4; if (bx < 1) bx = 1;
                uint32_t by = (mh + 3) / 4; if (by < 1) by = 1;
                uint32_t sz = bx * by * blockBytes;
                if (off + sz > byte_len) break;
                off += sz;
                validMips++;
                if (mw == 1 && mh == 1) break;
                mw = mw > 1 ? mw / 2 : 1;
                mh = mh > 1 ? mh / 2 : 1;
            }
            if (validMips == 0) return 0;
        }

        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:mtlFmt
                                                                                        width:width
                                                                                       height:height
                                                                                    mipmapped:(validMips > 1)];
        desc.mipmapLevelCount = validMips;
        id<MTLTexture> tex = [dev newTextureWithDescriptor:desc];
        if (!tex) return 0;

        uint32_t off = 0, mw = width, mh = height;
        for (uint32_t m = 0; m < validMips; m++) {
            uint32_t bpr, sz;
            if (blockBytes > 0) {
                uint32_t bx = (mw + 3) / 4; if (bx < 1) bx = 1;
                uint32_t by = (mh + 3) / 4; if (by < 1) by = 1;
                bpr = bx * blockBytes;
                sz = bpr * by;
            } else {
                bpr = mw * 4;
                sz = bpr * mh;
            }
            if (off + sz > byte_len) break;
            [tex replaceRegion:MTLRegionMake2D(0, 0, mw, mh) mipmapLevel:m withBytes:(pixels + off) bytesPerRow:bpr];
            off += sz;
            mw = mw > 1 ? mw / 2 : 1;
            mh = mh > 1 ? mh / 2 : 1;
        }

        uint32_t idOut = g_nextTexId++;
        g_textures[idOut] = tex;
        return idOut;
    }
}

uint32_t metal3d_upload_mesh(Metal3DRenderer *r,
                             const MetalVertex3D *verts, uint32_t vert_count,
                             const uint32_t *indices, uint32_t index_count) {
    if (!r || !r->device || !verts || !indices || vert_count == 0 || index_count == 0 || g_nextMeshId >= MAX_GPU_MESHES) return 0;
    @autoreleasepool {
        id<MTLDevice> dev = (__bridge id<MTLDevice>)r->device;
        id<MTLBuffer> vb = [dev newBufferWithBytes:verts length:vert_count * sizeof(MetalVertex3D) options:MTLResourceStorageModeShared];
        id<MTLBuffer> ib = [dev newBufferWithBytes:indices length:index_count * sizeof(uint32_t) options:MTLResourceStorageModeShared];
        if (!vb || !ib) return 0;
        uint32_t mid = g_nextMeshId++;
        g_meshes[mid].vbuf = vb;
        g_meshes[mid].ibuf = ib;
        g_meshes[mid].index_count = index_count;
        return mid;
    }
}

void metal3d_set_frame_camera(const float *view_proj_16,
                              float cam_x, float cam_y, float cam_z,
                              float sun_x, float sun_y, float sun_z,
                              float diff_r, float diff_g, float diff_b,
                              float amb_r, float amb_g, float amb_b) {
    memcpy(g_frameViewProj, view_proj_16, sizeof(float) * 16);
    g_frameCamPos[0] = cam_x; g_frameCamPos[1] = cam_y; g_frameCamPos[2] = cam_z; g_frameCamPos[3] = 1.0f;
    g_frameSunDir[0] = sun_x; g_frameSunDir[1] = sun_y; g_frameSunDir[2] = sun_z; g_frameSunDir[3] = 0.0f;
    g_frameSunDiff[0] = diff_r; g_frameSunDiff[1] = diff_g; g_frameSunDiff[2] = diff_b; g_frameSunDiff[3] = 1.0f;
    g_frameSunAmb[0] = amb_r; g_frameSunAmb[1] = amb_g; g_frameSunAmb[2] = amb_b; g_frameSunAmb[3] = 1.0f;
}

typedef struct {
    float light_vp[16];
    float model[16];
} MetalShadowUniforms;

void metal3d_set_frame_fog(uint32_t fog_tex_id, float world_w, float world_h, bool fog_enabled, float anim_time) {
    (void)anim_time;
    g_frameFogTexId = fog_tex_id;
    g_frameWorldBounds[0] = world_w > 1.0f ? world_w : 3100.0f;
    g_frameWorldBounds[1] = world_h > 1.0f ? world_h : 3100.0f;
    g_frameWorldBounds[2] = fog_enabled ? 1.0f : 0.0f;
    g_frameWorldBounds[3] = g_shadowReady ? 1.0f : 0.0f;
}

bool metal3d_begin_frame(Metal3DRenderer *r, void *ns_window, float clear_r, float clear_g, float clear_b) {
    if (!r || !r->layer || !r->queue) return false;
    @autoreleasepool {
        CAMetalLayer *layer = (__bridge CAMetalLayer *)r->layer;
        if (ns_window) {
            NSWindow *win = (__bridge NSWindow *)ns_window;
            NSView *cv = [win contentView];
            CGFloat scale = [win backingScaleFactor];
            if (scale <= 0) scale = 1.0;
            NSRect b = [cv bounds];
            r->logical_w = (float)b.size.width;
            r->logical_h = (float)b.size.height;
            uint32_t dw = (uint32_t)(b.size.width * scale);
            uint32_t dh = (uint32_t)(b.size.height * scale);
            if (dw > 0 && dh > 0 && (dw != (uint32_t)layer.drawableSize.width || dh != (uint32_t)layer.drawableSize.height)) {
                layer.contentsScale = scale;
                layer.drawableSize = CGSizeMake(dw, dh);
            }
            ensureDepthTexture(r, dw, dh);
        }

        id<CAMetalDrawable> drawable = [layer nextDrawable];
        if (!drawable) return false;

        id<MTLCommandQueue> queue = (__bridge id<MTLCommandQueue>)r->queue;
        id<MTLCommandBuffer> cmdBuf = [queue commandBuffer];

        g_curDrawable = drawable;
        g_curCmdBuf = cmdBuf;
        g_curEncoder = nil;
        g_shadowReady = false;
        g_frameRing = (g_frameRing + 1) % NUM_RING_FRAMES;
        g_fx3dCount = 0;
        g_hud2dCount = 0;
        r->in_frame = true;
        (void)clear_r; (void)clear_g; (void)clear_b;
        return true;
    }
}

void metal3d_begin_shadow_pass(Metal3DRenderer *r, const float *light_vp_16) {
    if (!r || !r->in_frame || !g_curCmdBuf || !g_shadowTex || !g_pipeShadow) return;
    memcpy(g_frameLightVP, light_vp_16, sizeof(float) * 16);
    MTLRenderPassDescriptor *sp = [MTLRenderPassDescriptor renderPassDescriptor];
    sp.depthAttachment.texture = g_shadowTex;
    sp.depthAttachment.loadAction = MTLLoadActionClear;
    sp.depthAttachment.storeAction = MTLStoreActionStore;
    sp.depthAttachment.clearDepth = 1.0;
    id<MTLRenderCommandEncoder> enc = [g_curCmdBuf renderCommandEncoderWithDescriptor:sp];
    [enc setRenderPipelineState:g_pipeShadow];
    [enc setDepthStencilState:(__bridge id<MTLDepthStencilState>)r->depth_state_opaque];
    [enc setDepthBias:1.5f slopeScale:2.0f clamp:0.01f];
    [enc setCullMode:MTLCullModeNone];
    g_curEncoder = enc;
    g_shadowReady = true;
}

void metal3d_draw_shadow_mesh(Metal3DRenderer *r, uint32_t mesh_id, const float *model_16) {
    if (!r || !r->in_frame || !g_curEncoder || mesh_id == 0 || mesh_id >= g_nextMeshId) return;
    GpuMeshSlot *slot = &g_meshes[mesh_id];
    if (!slot->vbuf || !slot->ibuf || slot->index_count == 0) return;
    MetalShadowUniforms su;
    memcpy(su.light_vp, g_frameLightVP, sizeof(float) * 16);
    memcpy(su.model, model_16, sizeof(float) * 16);
    [g_curEncoder setVertexBuffer:slot->vbuf offset:0 atIndex:0];
    [g_curEncoder setVertexBytes:&su length:sizeof(su) atIndex:1];
    [g_curEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
                             indexCount:slot->index_count
                              indexType:MTLIndexTypeUInt32
                            indexBuffer:slot->ibuf
                      indexBufferOffset:0];
}

void metal3d_end_shadow_pass(Metal3DRenderer *r, float clear_r, float clear_g, float clear_b) {
    if (!r || !r->in_frame || !g_curCmdBuf || !g_curDrawable) return;
    if (g_curEncoder) {
        [g_curEncoder endEncoding];
        g_curEncoder = nil;
    }
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = g_curDrawable.texture;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(clear_r, clear_g, clear_b, 1.0);
    rp.depthAttachment.texture = (__bridge id<MTLTexture>)r->depth_tex;
    rp.depthAttachment.loadAction = MTLLoadActionClear;
    rp.depthAttachment.storeAction = MTLStoreActionDontCare;
    rp.depthAttachment.clearDepth = 1.0;
    id<MTLRenderCommandEncoder> enc = [g_curCmdBuf renderCommandEncoderWithDescriptor:rp];
    [enc setCullMode:MTLCullModeNone];
    g_curEncoder = enc;
}

void metal3d_draw_mesh(Metal3DRenderer *r, uint32_t mesh_id, uint32_t tex_id,
                       const float *model_16, bool is_terrain,
                       float hc_r, float hc_g, float hc_b, float hc_blend,
                       float flash_r, float flash_g, float flash_b, float flash_blend,
                       float alpha_mult) {
    if (!r || !r->in_frame || !g_curEncoder || mesh_id == 0 || mesh_id >= g_nextMeshId) return;
    GpuMeshSlot *slot = &g_meshes[mesh_id];
    if (!slot->vbuf || !slot->ibuf || slot->index_count == 0) return;

    id<MTLRenderPipelineState> pipe = (__bridge id<MTLRenderPipelineState>)(is_terrain ? r->pipeline_terrain : r->pipeline_w3d);
    id<MTLDepthStencilState> ds = (__bridge id<MTLDepthStencilState>)((alpha_mult < 0.99f) ? r->depth_state_readonly : r->depth_state_opaque);
    id<MTLSamplerState> samp = (__bridge id<MTLSamplerState>)r->sampler_repeat;
    id<MTLTexture> tex = (tex_id < g_nextTexId && g_textures[tex_id]) ? g_textures[tex_id] : g_textures[0];

    MetalUniforms3D u;
    memcpy(u.view_proj, g_frameViewProj, sizeof(float) * 16);
    memcpy(u.model, model_16, sizeof(float) * 16);
    memcpy(u.light_vp, g_frameLightVP, sizeof(float) * 16);
    memcpy(u.sun_dir, g_frameSunDir, sizeof(float) * 4);
    memcpy(u.sun_diffuse, g_frameSunDiff, sizeof(float) * 4);
    memcpy(u.sun_ambient, g_frameSunAmb, sizeof(float) * 4);
    u.house_color[0] = hc_r; u.house_color[1] = hc_g; u.house_color[2] = hc_b; u.house_color[3] = hc_blend;
    u.flash_tint[0] = flash_r; u.flash_tint[1] = flash_g; u.flash_tint[2] = flash_b; u.flash_tint[3] = flash_blend;
    memcpy(u.camera_pos, g_frameCamPos, sizeof(float) * 4);
    u.camera_pos[3] = alpha_mult;
    memcpy(u.world_bounds, g_frameWorldBounds, sizeof(float) * 4);
    u.world_bounds[3] = g_shadowReady ? 1.0f : 0.0f;

    [g_curEncoder setRenderPipelineState:pipe];
    [g_curEncoder setDepthStencilState:ds];
    [g_curEncoder setVertexBuffer:slot->vbuf offset:0 atIndex:0];
    [g_curEncoder setVertexBytes:&u length:sizeof(u) atIndex:1];
    [g_curEncoder setFragmentBytes:&u length:sizeof(u) atIndex:1];
    [g_curEncoder setFragmentTexture:tex atIndex:0];
    [g_curEncoder setFragmentSamplerState:samp atIndex:0];
    if (is_terrain) {
        id<MTLTexture> fogTex = (g_frameFogTexId < g_nextTexId && g_textures[g_frameFogTexId]) ? g_textures[g_frameFogTexId] : g_textures[0];
        id<MTLSamplerState> fogSamp = (__bridge id<MTLSamplerState>)r->sampler_clamp;
        [g_curEncoder setFragmentTexture:fogTex atIndex:1];
        [g_curEncoder setFragmentSamplerState:fogSamp atIndex:1];
    }
    if (g_shadowTex && g_sampShadow) {
        [g_curEncoder setFragmentTexture:g_shadowTex atIndex:2];
        [g_curEncoder setFragmentSamplerState:g_sampShadow atIndex:2];
    }
    [g_curEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
                             indexCount:slot->index_count
                              indexType:MTLIndexTypeUInt32
                            indexBuffer:slot->ibuf
                      indexBufferOffset:0];
}

void metal3d_push_fx3d_tri(float x0, float y0, float z0,
                           float x1, float y1, float z1,
                           float x2, float y2, float z2,
                           float r, float g, float b, float a) {
    if (g_fx3dCount + 3 > MAX_FX3D_VERTS) return;
    MetalFx3DVertex *buf = (MetalFx3DVertex *)[g_fx3dBufs[g_frameRing] contents];
    buf[g_fx3dCount++] = (MetalFx3DVertex){ {x0, y0, z0}, {r, g, b, a} };
    buf[g_fx3dCount++] = (MetalFx3DVertex){ {x1, y1, z1}, {r, g, b, a} };
    buf[g_fx3dCount++] = (MetalFx3DVertex){ {x2, y2, z2}, {r, g, b, a} };
}

void metal3d_flush_fx3d(Metal3DRenderer *r) {
    if (!r || !r->in_frame || !g_curEncoder || g_fx3dCount == 0) return;
    id<MTLRenderPipelineState> pipe = (__bridge id<MTLRenderPipelineState>)r->pipeline_fx3d;
    id<MTLDepthStencilState> ds = (__bridge id<MTLDepthStencilState>)r->depth_state_readonly;
    [g_curEncoder setRenderPipelineState:pipe];
    [g_curEncoder setDepthStencilState:ds];
    [g_curEncoder setVertexBuffer:g_fx3dBufs[g_frameRing] offset:0 atIndex:0];
    [g_curEncoder setVertexBytes:g_frameViewProj length:sizeof(float) * 16 atIndex:1];
    [g_curEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:g_fx3dCount];
    g_fx3dCount = 0;
}

void metal3d_push_hud_rect(float x, float y, float w, float h, float r, float g, float b, float a) {
    if (g_hud2dCount + 6 > MAX_HUD2D_VERTS) return;
    MetalHud2DVertex *buf = (MetalHud2DVertex *)[g_hud2dBufs[g_frameRing] contents];
    MetalHud2DVertex v0 = { {x, y}, {0, 0}, {r, g, b, a} };
    MetalHud2DVertex v1 = { {x + w, y}, {1, 0}, {r, g, b, a} };
    MetalHud2DVertex v2 = { {x, y + h}, {0, 1}, {r, g, b, a} };
    MetalHud2DVertex v3 = { {x + w, y + h}, {1, 1}, {r, g, b, a} };
    buf[g_hud2dCount++] = v0; buf[g_hud2dCount++] = v1; buf[g_hud2dCount++] = v2;
    buf[g_hud2dCount++] = v1; buf[g_hud2dCount++] = v3; buf[g_hud2dCount++] = v2;
}

void metal3d_reset_mesh_pool_from(uint32_t keep_count) {
    if (keep_count < 1) keep_count = 1;
    for (uint32_t i = keep_count; i < g_nextMeshId; i++) {
        g_meshes[i].vbuf = nil;
        g_meshes[i].ibuf = nil;
        g_meshes[i].index_count = 0;
    }
    if (keep_count < g_nextMeshId) g_nextMeshId = keep_count;
}

void metal3d_flush_hud(Metal3DRenderer *r) {
    if (!r || !r->in_frame || !g_curEncoder || g_hud2dCount == 0) return;
    id<MTLRenderPipelineState> pipe = (__bridge id<MTLRenderPipelineState>)r->pipeline_hud2d;
    id<MTLDepthStencilState> ds = (__bridge id<MTLDepthStencilState>)r->depth_state_readonly;
    id<MTLSamplerState> samp = (__bridge id<MTLSamplerState>)r->sampler_clamp;
    float vp[2] = { r->logical_w, r->logical_h };

    [g_curEncoder setRenderPipelineState:pipe];
    [g_curEncoder setDepthStencilState:ds];
    [g_curEncoder setVertexBuffer:g_hud2dBufs[g_frameRing] offset:0 atIndex:0];
    [g_curEncoder setVertexBytes:vp length:sizeof(vp) atIndex:1];
    [g_curEncoder setFragmentTexture:g_textures[0] atIndex:0];
    [g_curEncoder setFragmentSamplerState:samp atIndex:0];
    [g_curEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:g_hud2dCount];
    g_hud2dCount = 0;
}

/// Immediately draws a textured 2D HUD quad (for HD MappedImage cameos & live terrain radar minimap!)
void metal3d_draw_hud_textured(Metal3DRenderer *r, uint32_t tex_id,
                               float x, float y, float w, float h,
                               float u0, float v0, float u1, float v1,
                               float cr, float cg, float cb, float ca) {
    if (!r || !r->in_frame || !g_curEncoder) return;
    // Flush any queued solid HUD quads underneath first so layering order is preserved
    metal3d_flush_hud(r);

    id<MTLRenderPipelineState> pipe = (__bridge id<MTLRenderPipelineState>)r->pipeline_hud2d;
    id<MTLDepthStencilState> ds = (__bridge id<MTLDepthStencilState>)r->depth_state_readonly;
    id<MTLSamplerState> samp = (__bridge id<MTLSamplerState>)r->sampler_clamp;
    id<MTLTexture> tex = (tex_id < g_nextTexId && g_textures[tex_id]) ? g_textures[tex_id] : g_textures[0];
    float vp[2] = { r->logical_w, r->logical_h };

    MetalHud2DVertex verts[6] = {
        { {x, y},         {u0, v0}, {cr, cg, cb, ca} },
        { {x + w, y},     {u1, v0}, {cr, cg, cb, ca} },
        { {x, y + h},     {u0, v1}, {cr, cg, cb, ca} },
        { {x + w, y},     {u1, v0}, {cr, cg, cb, ca} },
        { {x + w, y + h}, {u1, v1}, {cr, cg, cb, ca} },
        { {x, y + h},     {u0, v1}, {cr, cg, cb, ca} },
    };

    [g_curEncoder setRenderPipelineState:pipe];
    [g_curEncoder setDepthStencilState:ds];
    [g_curEncoder setVertexBytes:verts length:sizeof(verts) atIndex:0];
    [g_curEncoder setVertexBytes:vp length:sizeof(vp) atIndex:1];
    [g_curEncoder setFragmentTexture:tex atIndex:0];
    [g_curEncoder setFragmentSamplerState:samp atIndex:0];
    [g_curEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
}

void metal3d_update_rgba_texture(Metal3DRenderer *r, uint32_t tex_id,
                                 uint32_t width, uint32_t height, const uint8_t *rgba) {
    if (!r || !rgba || tex_id == 0 || tex_id >= g_nextTexId || !g_textures[tex_id]) return;
    [g_textures[tex_id] replaceRegion:MTLRegionMake2D(0, 0, width, height)
                          mipmapLevel:0
                            withBytes:rgba
                          bytesPerRow:width * 4];
}

void metal3d_end_frame(Metal3DRenderer *r) {
    if (!r || !r->in_frame) return;
    @autoreleasepool {
        metal3d_flush_fx3d(r);
        metal3d_flush_hud(r);
        [g_curEncoder endEncoding];
        [g_curCmdBuf presentDrawable:g_curDrawable];
        [g_curCmdBuf commit];
        g_curEncoder = nil;
        g_curCmdBuf = nil;
        g_curDrawable = nil;
        r->in_frame = false;
    }
}
