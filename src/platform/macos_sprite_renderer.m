// macOS Sprite Renderer with Metal
// Extends the basic renderer with textured sprite support

#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>

typedef struct {
    void *metal_device;
    void *metal_command_queue;
    void *metal_layer;
    void *pipeline_state;
    void *sampler_state;
    void *vertex_buffer;
    void *color_pipeline_state;  // Pipeline for colored shapes
    void *color_vertex_buffer;   // Buffer for colored shapes
    float viewport_width;
    float viewport_height;
} SpriteRenderer;

#define MAX_BATCH_VERTICES 98304 // ~16,384 quads per flush
#define NUM_FRAME_BUFFERS 3

static id<MTLBuffer> g_batchBuffers[NUM_FRAME_BUFFERS] = {nil, nil, nil};
static uint32_t g_batchFrameIndex = 0;
static uint32_t g_batchVertexCount = 0;
static float *g_batchPtr = NULL;

static void flushColorBatch(SpriteRenderer *renderer, id<MTLRenderCommandEncoder> renderEncoder) {
    if (g_batchVertexCount == 0 || !renderEncoder || !renderer) return;
    id<MTLRenderPipelineState> colorPipelineState = (__bridge id<MTLRenderPipelineState>)renderer->color_pipeline_state;
    id<MTLBuffer> buf = g_batchBuffers[g_batchFrameIndex];
    if (!colorPipelineState || !buf) {
        g_batchVertexCount = 0;
        return;
    }

    [renderEncoder setRenderPipelineState:colorPipelineState];
    [renderEncoder setVertexBuffer:buf offset:0 atIndex:0];
    float viewport[2] = {renderer->viewport_width, renderer->viewport_height};
    [renderEncoder setVertexBytes:viewport length:sizeof(viewport) atIndex:1];
    [renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:g_batchVertexCount];

    g_batchVertexCount = 0;
    // Rotate buffer if flushing mid-frame so subsequent draws don't overwrite in-flight vertices
    g_batchFrameIndex = (g_batchFrameIndex + 1) % NUM_FRAME_BUFFERS;
    g_batchPtr = (float *)[g_batchBuffers[g_batchFrameIndex] contents];
}

static inline void pushColorVertex(float x, float y, float r, float g, float b, float a) {
    uint32_t base = g_batchVertexCount * 6;
    g_batchPtr[base + 0] = x;
    g_batchPtr[base + 1] = y;
    g_batchPtr[base + 2] = r;
    g_batchPtr[base + 3] = g;
    g_batchPtr[base + 4] = b;
    g_batchPtr[base + 5] = a;
    g_batchVertexCount++;
}

// Vertex structure matching the Metal shader
typedef struct {
    float position[2];
    float texCoord[2];
} Vertex;

// Colored vertex structure for shapes
typedef struct {
    float position[2];
    float color[4];
} ColorVertex;

// Create sprite renderer
SpriteRenderer sprite_renderer_create(void *ns_window) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)ns_window;
        NSLog(@"Creating sprite renderer for window: %@", window);

        // Get Metal device
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            NSLog(@"ERROR: Metal is not supported on this device");
            SpriteRenderer result = {0};
            return result;
        }
        NSLog(@"Metal device: %@", device.name);

        // Create command queue
        id<MTLCommandQueue> commandQueue = [device newCommandQueue];
        if (!commandQueue) {
            NSLog(@"ERROR: Failed to create command queue");
            SpriteRenderer result = {0};
            return result;
        }

        // Create Metal layer
        CAMetalLayer *metalLayer = [CAMetalLayer layer];
        metalLayer.device = device;
        metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        metalLayer.framebufferOnly = YES; // Set to YES for better performance (we don't sample from it)

        // Setup window - IMPORTANT: setWantsLayer must be called before setLayer
        NSView *contentView = [window contentView];
        [contentView setWantsLayer:YES];
        [contentView setLayer:metalLayer];

        // Get screen scale factor
        CGFloat scale = [[NSScreen mainScreen] backingScaleFactor];
        NSLog(@"Screen scale factor: %f", scale);

        // Set up layer properties
        NSRect frame = [contentView frame];
        metalLayer.frame = contentView.bounds;
        metalLayer.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        metalLayer.contentsScale = scale;
        metalLayer.drawableSize = CGSizeMake(frame.size.width * scale, frame.size.height * scale);
        NSLog(@"Content view frame: %.0f x %.0f", frame.size.width, frame.size.height);
        NSLog(@"Drawable size: %.0f x %.0f", metalLayer.drawableSize.width, metalLayer.drawableSize.height);

        // Compile shaders from source string (inline shader code)
        NSString *shaderSource = @
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "struct Vertex { float2 position; float2 texCoord; };\n"
            "struct RasterizerData { float4 position [[position]]; float2 texCoord; };\n"
            "vertex RasterizerData vertex_main(uint vertexID [[vertex_id]], constant Vertex *vertices [[buffer(0)]], constant float2 *viewportSize [[buffer(1)]]) {\n"
            "    RasterizerData out;\n"
            "    float2 pos = vertices[vertexID].position;\n"
            "    out.texCoord = vertices[vertexID].texCoord;\n"
            "    float2 viewport = *viewportSize;\n"
            "    float2 ndc;\n"
            "    ndc.x = (pos.x / viewport.x) * 2.0 - 1.0;\n"
            "    ndc.y = 1.0 - (pos.y / viewport.y) * 2.0;\n"
            "    out.position = float4(ndc, 0.0, 1.0);\n"
            "    return out;\n"
            "}\n"
            "fragment float4 fragment_main(RasterizerData in [[stage_in]], texture2d<float> texture [[texture(0)]], sampler texSampler [[sampler(0)]]) {\n"
            "    return texture.sample(texSampler, in.texCoord);\n"
            "}\n";

        NSError *error = nil;
        id<MTLLibrary> library = [device newLibraryWithSource:shaderSource options:nil error:&error];
        if (!library) {
            NSLog(@"Failed to compile shaders: %@", error);
            SpriteRenderer result = {0};
            return result;
        }

        id<MTLFunction> vertexFunction = [library newFunctionWithName:@"vertex_main"];
        id<MTLFunction> fragmentFunction = [library newFunctionWithName:@"fragment_main"];

        // Create pipeline state
        MTLRenderPipelineDescriptor *pipelineDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
        pipelineDescriptor.vertexFunction = vertexFunction;
        pipelineDescriptor.fragmentFunction = fragmentFunction;
        pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;

        // Enable blending for transparency
        pipelineDescriptor.colorAttachments[0].blendingEnabled = YES;
        pipelineDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
        pipelineDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
        pipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        pipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorSourceAlpha;
        pipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

        id<MTLRenderPipelineState> pipelineState = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
        if (!pipelineState) {
            NSLog(@"Failed to create pipeline state: %@", error);
            SpriteRenderer result = {0};
            return result;
        }

        // Create sampler state
        MTLSamplerDescriptor *samplerDescriptor = [[MTLSamplerDescriptor alloc] init];
        samplerDescriptor.minFilter = MTLSamplerMinMagFilterLinear;
        samplerDescriptor.magFilter = MTLSamplerMinMagFilterLinear;
        samplerDescriptor.sAddressMode = MTLSamplerAddressModeClampToEdge;
        samplerDescriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;

        id<MTLSamplerState> samplerState = [device newSamplerStateWithDescriptor:samplerDescriptor];

        // Create vertex buffer for a quad (2 triangles)
        Vertex quadVertices[] = {
            {{0, 0}, {0, 0}},       // Top-left
            {{0, 0}, {1, 0}},       // Top-right
            {{0, 0}, {0, 1}},       // Bottom-left
            {{0, 0}, {1, 0}},       // Top-right
            {{0, 0}, {1, 1}},       // Bottom-right
            {{0, 0}, {0, 1}},       // Bottom-left
        };

        id<MTLBuffer> vertexBuffer = [device newBufferWithBytes:quadVertices
                                                          length:sizeof(quadVertices)
                                                         options:MTLResourceStorageModeShared];

        // Create color shaders for colored rectangles
        // Reading raw floats from buffer: [x, y, r, g, b, a] per vertex = 6 floats
        NSString *colorShaderSource = @
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "\n"
            "struct ColorRasterizerData {\n"
            "    float4 position [[position]];\n"
            "    float4 color;\n"
            "};\n"
            "\n"
            "vertex ColorRasterizerData color_vertex_main(\n"
            "    uint vertexID [[vertex_id]],\n"
            "    constant float *vertexData [[buffer(0)]],\n"
            "    constant float *viewportData [[buffer(1)]]) {\n"
            "    \n"
            "    ColorRasterizerData out;\n"
            "    \n"
            "    // Each vertex has 6 floats: x, y, r, g, b, a\n"
            "    uint idx = vertexID * 6;\n"
            "    float2 pos = float2(vertexData[idx], vertexData[idx + 1]);\n"
            "    out.color = float4(vertexData[idx + 2], vertexData[idx + 3], vertexData[idx + 4], vertexData[idx + 5]);\n"
            "    \n"
            "    // viewport is 2 floats: width, height\n"
            "    float2 viewport = float2(viewportData[0], viewportData[1]);\n"
            "    \n"
            "    // Convert from screen coordinates (0,0 = top-left) to NDC (-1,-1 to 1,1)\n"
            "    float2 ndc;\n"
            "    ndc.x = (pos.x / viewport.x) * 2.0 - 1.0;\n"
            "    ndc.y = 1.0 - (pos.y / viewport.y) * 2.0;\n"
            "    \n"
            "    out.position = float4(ndc, 0.0, 1.0);\n"
            "    return out;\n"
            "}\n"
            "\n"
            "fragment float4 color_fragment_main(ColorRasterizerData in [[stage_in]]) {\n"
            "    return in.color;\n"
            "}\n";

        id<MTLLibrary> colorLibrary = [device newLibraryWithSource:colorShaderSource options:nil error:&error];
        if (!colorLibrary) {
            NSLog(@"Failed to compile color shaders: %@", error);
        }

        id<MTLFunction> colorVertexFunction = [colorLibrary newFunctionWithName:@"color_vertex_main"];
        id<MTLFunction> colorFragmentFunction = [colorLibrary newFunctionWithName:@"color_fragment_main"];

        // Create color pipeline state
        MTLRenderPipelineDescriptor *colorPipelineDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
        colorPipelineDescriptor.vertexFunction = colorVertexFunction;
        colorPipelineDescriptor.fragmentFunction = colorFragmentFunction;
        colorPipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;

        // Enable blending for transparency
        colorPipelineDescriptor.colorAttachments[0].blendingEnabled = YES;
        colorPipelineDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
        colorPipelineDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
        colorPipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        colorPipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorSourceAlpha;
        colorPipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        colorPipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

        id<MTLRenderPipelineState> colorPipelineState = [device newRenderPipelineStateWithDescriptor:colorPipelineDescriptor error:&error];
        if (!colorPipelineState) {
            NSLog(@"Failed to create color pipeline state: %@", error);
        }

        // Create triple-buffered dynamic batch buffers for colored geometry
        for (int i = 0; i < NUM_FRAME_BUFFERS; i++) {
            g_batchBuffers[i] = [device newBufferWithLength:sizeof(float) * 6 * MAX_BATCH_VERTICES
                                                    options:MTLResourceStorageModeShared];
        }
        g_batchFrameIndex = 0;
        g_batchVertexCount = 0;
        g_batchPtr = (float *)[g_batchBuffers[0] contents];

        // Create color vertex buffer (kept for struct compatibility)
        const int circleSegments = 64;
        const int colorVertexCount = circleSegments * 6; // 2 triangles per segment
        id<MTLBuffer> colorVertexBuffer = [device newBufferWithLength:sizeof(ColorVertex) * colorVertexCount
                                                              options:MTLResourceStorageModeShared];

        SpriteRenderer result;
        result.metal_device = (__bridge_retained void *)device;
        result.metal_command_queue = (__bridge_retained void *)commandQueue;
        result.metal_layer = (__bridge_retained void *)metalLayer;
        result.pipeline_state = (__bridge_retained void *)pipelineState;
        result.sampler_state = (__bridge_retained void *)samplerState;
        result.vertex_buffer = (__bridge_retained void *)vertexBuffer;
        result.color_pipeline_state = (__bridge_retained void *)colorPipelineState;
        result.color_vertex_buffer = (__bridge_retained void *)colorVertexBuffer;
        result.viewport_width = frame.size.width;
        result.viewport_height = frame.size.height;

        return result;
    }
}

// Create texture from raw BGRA data
void *sprite_renderer_create_texture(SpriteRenderer *renderer, uint32_t width, uint32_t height, const uint8_t *data) {
    @autoreleasepool {
        id<MTLDevice> device = (__bridge id<MTLDevice>)renderer->metal_device;

        MTLTextureDescriptor *textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                                     width:width
                                                                                                    height:height
                                                                                                 mipmapped:NO];
        textureDescriptor.usage = MTLTextureUsageShaderRead;

        id<MTLTexture> texture = [device newTextureWithDescriptor:textureDescriptor];

        MTLRegion region = MTLRegionMake2D(0, 0, width, height);
        [texture replaceRegion:region mipmapLevel:0 withBytes:data bytesPerRow:width * 4];

        return (__bridge_retained void *)texture;
    }
}

// Render context that holds all objects for a frame
typedef struct {
    void *drawable;
    void *command_buffer;
    void *render_encoder;
} RenderContext;

// Static frame counter for debug logging
static int frameCount = 0;

// Begin a new frame
// NOTE: No autoreleasepool here - we manually retain objects and release them in end_frame
RenderContext sprite_renderer_begin_frame(SpriteRenderer *renderer) {
    RenderContext ctx = {0};

    CAMetalLayer *layer = (__bridge CAMetalLayer *)renderer->metal_layer;
    if (!layer) {
        NSLog(@"ERROR: Metal layer is NULL");
        return ctx;
    }

    // Log once on first frame
    if (frameCount == 0) {
        NSLog(@"First frame - Metal layer: %@", layer);
        NSLog(@"Layer device: %@", layer.device);
        NSLog(@"Layer pixel format: %lu", (unsigned long)layer.pixelFormat);
        NSLog(@"Layer drawable size: %.0f x %.0f", layer.drawableSize.width, layer.drawableSize.height);
        NSLog(@"Layer frame: %.0f x %.0f", layer.frame.size.width, layer.frame.size.height);
        NSLog(@"Layer contents scale: %f", layer.contentsScale);
    }

    // Sync Retina backing scale factor (handles dragging window across displays!) and live drawable size
    CGFloat scale = layer.contentsScale;
    id layerDelegate = layer.delegate;
    if (layerDelegate && [layerDelegate isKindOfClass:[NSView class]]) {
        NSWindow *ownerWindow = [(NSView *)layerDelegate window];
        if (ownerWindow && ownerWindow.backingScaleFactor > 0) {
            scale = ownerWindow.backingScaleFactor;
        }
    }
    if (scale <= 0) scale = [[NSScreen mainScreen] backingScaleFactor];
    if (scale <= 0) scale = 1.0;
    if (fabs(layer.contentsScale - scale) > 0.01) {
        layer.contentsScale = scale;
    }

    CGSize boundsSize = layer.bounds.size;
    if (boundsSize.width > 0 && boundsSize.height > 0) {
        CGSize expectedDrawable = CGSizeMake(round(boundsSize.width * scale), round(boundsSize.height * scale));
        if (fabs(layer.drawableSize.width - expectedDrawable.width) > 0.5 ||
            fabs(layer.drawableSize.height - expectedDrawable.height) > 0.5) {
            layer.drawableSize = expectedDrawable;
        }
    }

    CGSize drawableSize = layer.drawableSize;
    if (drawableSize.width <= 0 || drawableSize.height <= 0) {
        NSLog(@"ERROR: Cannot determine drawable size");
        return ctx;
    }

    renderer->viewport_width = (float)(drawableSize.width / scale);
    renderer->viewport_height = (float)(drawableSize.height / scale);

    // Advance triple-buffered batch buffer for this frame
    g_batchFrameIndex = (g_batchFrameIndex + 1) % NUM_FRAME_BUFFERS;
    g_batchVertexCount = 0;
    if (g_batchBuffers[g_batchFrameIndex]) {
        g_batchPtr = (float *)[g_batchBuffers[g_batchFrameIndex] contents];
    }

    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (!drawable) {
        if (frameCount < 5) {
            NSLog(@"WARNING: Failed to get drawable on frame %d - layer may not be ready", frameCount);
        }
        frameCount++;
        return ctx;
    }

    id<MTLCommandQueue> commandQueue = (__bridge id<MTLCommandQueue>)renderer->metal_command_queue;
    if (!commandQueue) {
        NSLog(@"ERROR: Command queue is NULL");
        return ctx;
    }

    id<MTLCommandBuffer> commandBuffer = [commandQueue commandBuffer];
    if (!commandBuffer) {
        NSLog(@"ERROR: Failed to create command buffer");
        return ctx;
    }

    MTLRenderPassDescriptor *renderPassDescriptor = [MTLRenderPassDescriptor renderPassDescriptor];
    renderPassDescriptor.colorAttachments[0].texture = drawable.texture;
    renderPassDescriptor.colorAttachments[0].loadAction = MTLLoadActionClear;
    // Desert sand color for background (like original C&C Generals)
    renderPassDescriptor.colorAttachments[0].clearColor = MTLClearColorMake(0.76, 0.66, 0.46, 1.0);
    renderPassDescriptor.colorAttachments[0].storeAction = MTLStoreActionStore;

    id<MTLRenderCommandEncoder> renderEncoder = [commandBuffer renderCommandEncoderWithDescriptor:renderPassDescriptor];
    if (!renderEncoder) {
        NSLog(@"ERROR: Failed to create render encoder");
        return ctx;
    }

    // Log first successful frame
    if (frameCount == 0) {
        NSLog(@"First frame rendering successfully - viewport: %.0f x %.0f", renderer->viewport_width, renderer->viewport_height);
    }

    // Set viewport to match our coordinate system (in points, not pixels)
    MTLViewport viewport;
    viewport.originX = 0;
    viewport.originY = 0;
    viewport.width = drawableSize.width;
    viewport.height = drawableSize.height;
    viewport.znear = 0.0;
    viewport.zfar = 1.0;
    [renderEncoder setViewport:viewport];

    // Retain all objects for the frame - these will be released in end_frame
    // Using __bridge_retained transfers ownership to the void* pointer
    ctx.drawable = (__bridge_retained void *)drawable;
    ctx.command_buffer = (__bridge_retained void *)commandBuffer;
    ctx.render_encoder = (__bridge_retained void *)renderEncoder;

    frameCount++;

    return ctx;
}

// Static counter for end frame logging
static int endFrameCount = 0;

// End frame and present
void sprite_renderer_end_frame(SpriteRenderer *renderer, RenderContext *ctx) {
    (void)renderer; // Unused but kept for API consistency

    if (!ctx->render_encoder) {
        if (endFrameCount < 5) {
            NSLog(@"WARNING: end_frame called with no render encoder on frame %d", endFrameCount);
        }
        return;
    }

    @autoreleasepool {
        id<MTLRenderCommandEncoder> renderEncoder = (__bridge_transfer id<MTLRenderCommandEncoder>)ctx->render_encoder;
        id<MTLCommandBuffer> commandBuffer = (__bridge_transfer id<MTLCommandBuffer>)ctx->command_buffer;
        id<CAMetalDrawable> drawable = (__bridge_transfer id<CAMetalDrawable>)ctx->drawable;

        // Flush all batched colored geometry in a single GPU draw call
        flushColorBatch(renderer, renderEncoder);

        [renderEncoder endEncoding];
        [commandBuffer presentDrawable:drawable];
        [commandBuffer commit];

        ctx->drawable = NULL;
        ctx->command_buffer = NULL;
        ctx->render_encoder = NULL;

        endFrameCount++;
    }
}

// Draw a sprite within a render pass
void sprite_renderer_draw_sprite_batched(SpriteRenderer *renderer, RenderContext *ctx, void *texture_ptr, float x, float y, float width, float height) {
    if (!ctx->render_encoder) return;

    id<MTLRenderCommandEncoder> renderEncoder = (__bridge id<MTLRenderCommandEncoder>)ctx->render_encoder;
    flushColorBatch(renderer, renderEncoder);
    id<MTLRenderPipelineState> pipelineState = (__bridge id<MTLRenderPipelineState>)renderer->pipeline_state;
    id<MTLSamplerState> samplerState = (__bridge id<MTLSamplerState>)renderer->sampler_state;
    id<MTLBuffer> vertexBuffer = (__bridge id<MTLBuffer>)renderer->vertex_buffer;
    id<MTLTexture> texture = (__bridge id<MTLTexture>)texture_ptr;

    // Update vertex positions
    Vertex *vertices = (Vertex *)[vertexBuffer contents];
    vertices[0] = (Vertex){{x, y}, {0, 0}};
    vertices[1] = (Vertex){{x + width, y}, {1, 0}};
    vertices[2] = (Vertex){{x, y + height}, {0, 1}};
    vertices[3] = (Vertex){{x + width, y}, {1, 0}};
    vertices[4] = (Vertex){{x + width, y + height}, {1, 1}};
    vertices[5] = (Vertex){{x, y + height}, {0, 1}};

    [renderEncoder setRenderPipelineState:pipelineState];
    [renderEncoder setVertexBuffer:vertexBuffer offset:0 atIndex:0];

    float viewport[] = {renderer->viewport_width, renderer->viewport_height};
    [renderEncoder setVertexBytes:viewport length:sizeof(viewport) atIndex:1];

    [renderEncoder setFragmentTexture:texture atIndex:0];
    [renderEncoder setFragmentSamplerState:samplerState atIndex:0];

    [renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
}

// Draw a filled rectangle (batched)
void sprite_renderer_draw_rect(SpriteRenderer *renderer, RenderContext *ctx, float x, float y, float width, float height, float r, float g, float b, float a) {
    if (!ctx->render_encoder || !g_batchPtr || width <= 0.0f || height <= 0.0f) return;

    if (g_batchVertexCount + 6 > MAX_BATCH_VERTICES) {
        id<MTLRenderCommandEncoder> renderEncoder = (__bridge id<MTLRenderCommandEncoder>)ctx->render_encoder;
        flushColorBatch(renderer, renderEncoder);
    }

    float x2 = x + width;
    float y2 = y + height;

    pushColorVertex(x,  y,  r, g, b, a);
    pushColorVertex(x2, y,  r, g, b, a);
    pushColorVertex(x,  y2, r, g, b, a);

    pushColorVertex(x2, y,  r, g, b, a);
    pushColorVertex(x2, y2, r, g, b, a);
    pushColorVertex(x,  y2, r, g, b, a);
}

// Draw a thick line segment (batched)
void sprite_renderer_draw_line(SpriteRenderer *renderer, RenderContext *ctx, float x1, float y1, float x2, float y2, float thickness, float r, float g, float b, float a) {
    if (!ctx->render_encoder || !g_batchPtr) return;

    float dx = x2 - x1;
    float dy = y2 - y1;
    float len = sqrtf(dx * dx + dy * dy);
    if (len < 0.001f) return;

    if (g_batchVertexCount + 6 > MAX_BATCH_VERTICES) {
        id<MTLRenderCommandEncoder> renderEncoder = (__bridge id<MTLRenderCommandEncoder>)ctx->render_encoder;
        flushColorBatch(renderer, renderEncoder);
    }

    float nx = (-dy / len) * (thickness * 0.5f);
    float ny = (dx / len) * (thickness * 0.5f);

    pushColorVertex(x1 + nx, y1 + ny, r, g, b, a);
    pushColorVertex(x2 + nx, y2 + ny, r, g, b, a);
    pushColorVertex(x1 - nx, y1 - ny, r, g, b, a);

    pushColorVertex(x2 + nx, y2 + ny, r, g, b, a);
    pushColorVertex(x2 - nx, y2 - ny, r, g, b, a);
    pushColorVertex(x1 - nx, y1 - ny, r, g, b, a);
}

// Draw a filled circle (batched)
void sprite_renderer_draw_filled_circle(SpriteRenderer *renderer, RenderContext *ctx, float center_x, float center_y, float radius, float r, float g, float b, float a) {
    if (!ctx->render_encoder || !g_batchPtr || radius <= 0.0f) return;

    const int segments = 20;
    const uint32_t needed = (uint32_t)(segments * 3);
    if (g_batchVertexCount + needed > MAX_BATCH_VERTICES) {
        id<MTLRenderCommandEncoder> renderEncoder = (__bridge id<MTLRenderCommandEncoder>)ctx->render_encoder;
        flushColorBatch(renderer, renderEncoder);
    }

    const float step = (2.0f * (float)M_PI) / (float)segments;
    for (int i = 0; i < segments; i++) {
        float a1 = (float)i * step;
        float a2 = (float)(i + 1) * step;
        pushColorVertex(center_x, center_y, r, g, b, a);
        pushColorVertex(center_x + cosf(a1) * radius, center_y + sinf(a1) * radius, r, g, b, a);
        pushColorVertex(center_x + cosf(a2) * radius, center_y + sinf(a2) * radius, r, g, b, a);
    }
}

// Draw a selection circle ring (batched)
void sprite_renderer_draw_selection_circle(SpriteRenderer *renderer, RenderContext *ctx, float center_x, float center_y, float radius, float r, float g, float b, float a) {
    if (!ctx->render_encoder || !g_batchPtr || radius <= 0.0f) return;

    const int segments = 28;
    const uint32_t needed = (uint32_t)(segments * 6);
    if (g_batchVertexCount + needed > MAX_BATCH_VERTICES) {
        id<MTLRenderCommandEncoder> renderEncoder = (__bridge id<MTLRenderCommandEncoder>)ctx->render_encoder;
        flushColorBatch(renderer, renderEncoder);
    }

    const float thickness = 2.5f;
    const float r_out = radius + thickness * 0.5f;
    const float r_in = fmaxf(0.0f, radius - thickness * 0.5f);
    const float step = (2.0f * (float)M_PI) / (float)segments;

    for (int i = 0; i < segments; i++) {
        float a1 = (float)i * step;
        float a2 = (float)(i + 1) * step;
        float c1 = cosf(a1), s1 = sinf(a1);
        float c2 = cosf(a2), s2 = sinf(a2);

        float x1o = center_x + c1 * r_out, y1o = center_y + s1 * r_out;
        float x1i = center_x + c1 * r_in,  y1i = center_y + s1 * r_in;
        float x2o = center_x + c2 * r_out, y2o = center_y + s2 * r_out;
        float x2i = center_x + c2 * r_in,  y2i = center_y + s2 * r_in;

        pushColorVertex(x1o, y1o, r, g, b, a);
        pushColorVertex(x2o, y2o, r, g, b, a);
        pushColorVertex(x1i, y1i, r, g, b, a);

        pushColorVertex(x2o, y2o, r, g, b, a);
        pushColorVertex(x2i, y2i, r, g, b, a);
        pushColorVertex(x1i, y1i, r, g, b, a);
    }
}

// Render a sprite (old single-call interface - deprecated but kept for compatibility)
bool sprite_renderer_draw_sprite(SpriteRenderer *renderer, void *texture_ptr, float x, float y, float width, float height) {
    @autoreleasepool {
        CAMetalLayer *layer = (__bridge CAMetalLayer *)renderer->metal_layer;
        id<MTLCommandQueue> commandQueue = (__bridge id<MTLCommandQueue>)renderer->metal_command_queue;
        id<MTLRenderPipelineState> pipelineState = (__bridge id<MTLRenderPipelineState>)renderer->pipeline_state;
        id<MTLSamplerState> samplerState = (__bridge id<MTLSamplerState>)renderer->sampler_state;
        id<MTLBuffer> vertexBuffer = (__bridge id<MTLBuffer>)renderer->vertex_buffer;
        id<MTLTexture> texture = (__bridge id<MTLTexture>)texture_ptr;

        id<CAMetalDrawable> drawable = [layer nextDrawable];
        if (!drawable) return false;

        // Update vertex positions
        Vertex *vertices = (Vertex *)[vertexBuffer contents];
        vertices[0] = (Vertex){{x, y}, {0, 0}};
        vertices[1] = (Vertex){{x + width, y}, {1, 0}};
        vertices[2] = (Vertex){{x, y + height}, {0, 1}};
        vertices[3] = (Vertex){{x + width, y}, {1, 0}};
        vertices[4] = (Vertex){{x + width, y + height}, {1, 1}};
        vertices[5] = (Vertex){{x, y + height}, {0, 1}};

        id<MTLCommandBuffer> commandBuffer = [commandQueue commandBuffer];

        MTLRenderPassDescriptor *renderPassDescriptor = [MTLRenderPassDescriptor renderPassDescriptor];
        renderPassDescriptor.colorAttachments[0].texture = drawable.texture;
        renderPassDescriptor.colorAttachments[0].loadAction = MTLLoadActionClear;
        renderPassDescriptor.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
        renderPassDescriptor.colorAttachments[0].storeAction = MTLStoreActionStore;

        id<MTLRenderCommandEncoder> renderEncoder = [commandBuffer renderCommandEncoderWithDescriptor:renderPassDescriptor];

        [renderEncoder setRenderPipelineState:pipelineState];
        [renderEncoder setVertexBuffer:vertexBuffer offset:0 atIndex:0];

        float viewport[] = {renderer->viewport_width, renderer->viewport_height};
        [renderEncoder setVertexBytes:viewport length:sizeof(viewport) atIndex:1];

        [renderEncoder setFragmentTexture:texture atIndex:0];
        [renderEncoder setFragmentSamplerState:samplerState atIndex:0];

        [renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];

        [renderEncoder endEncoding];

        [commandBuffer presentDrawable:drawable];
        [commandBuffer commit];

        return true;
    }
}

// Destroy texture
void sprite_renderer_destroy_texture(void *texture_ptr) {
    @autoreleasepool {
        if (texture_ptr) {
            id<MTLTexture> texture = (__bridge_transfer id<MTLTexture>)texture_ptr;
            (void)texture;
        }
    }
}

// Destroy renderer
void sprite_renderer_destroy(SpriteRenderer *renderer) {
    @autoreleasepool {
        for (int i = 0; i < NUM_FRAME_BUFFERS; i++) {
            g_batchBuffers[i] = nil;
        }
        g_batchPtr = NULL;
        g_batchVertexCount = 0;

        if (renderer->color_vertex_buffer) {
            id<MTLBuffer> buffer = (__bridge_transfer id<MTLBuffer>)renderer->color_vertex_buffer;
            (void)buffer;
        }
        if (renderer->color_pipeline_state) {
            id<MTLRenderPipelineState> pipeline = (__bridge_transfer id<MTLRenderPipelineState>)renderer->color_pipeline_state;
            (void)pipeline;
        }
        if (renderer->vertex_buffer) {
            id<MTLBuffer> buffer = (__bridge_transfer id<MTLBuffer>)renderer->vertex_buffer;
            (void)buffer;
        }
        if (renderer->sampler_state) {
            id<MTLSamplerState> sampler = (__bridge_transfer id<MTLSamplerState>)renderer->sampler_state;
            (void)sampler;
        }
        if (renderer->pipeline_state) {
            id<MTLRenderPipelineState> pipeline = (__bridge_transfer id<MTLRenderPipelineState>)renderer->pipeline_state;
            (void)pipeline;
        }
        if (renderer->metal_layer) {
            CAMetalLayer *layer = (__bridge_transfer CAMetalLayer *)renderer->metal_layer;
            (void)layer;
        }
        if (renderer->metal_command_queue) {
            id<MTLCommandQueue> queue = (__bridge_transfer id<MTLCommandQueue>)renderer->metal_command_queue;
            (void)queue;
        }
        if (renderer->metal_device) {
            id<MTLDevice> device = (__bridge_transfer id<MTLDevice>)renderer->metal_device;
            (void)device;
        }
    }
}
