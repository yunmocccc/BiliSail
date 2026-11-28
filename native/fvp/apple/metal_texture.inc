// Build-local replacement for wang-bin/fvp e816374 (BSD-3-Clause).
// Keep the decoder target private; publish only completed, write-once IOSurfaces.
//
// iPad Air 4 tuning: every published frame used to allocate a fresh 4K BGRA
// IOSurface (~33 MB), which is a large amount of allocator and memory-bandwidth
// churn at 2x playback. A bounded CVPixelBufferPool recycles those surfaces.
// The pool also acts as backpressure: when Flutter still holds the allowed
// number of frames, the newest copy is skipped instead of allocating without
// limit, so latency cannot grow silently.
#import <dispatch/dispatch.h>
#include <atomic>

@interface MetalTexture : NSObject<FlutterTexture>
- (instancetype _Nullable)initWithWidth:(int)width height:(int)height;
- (void)bindRegistry:(NSObject<FlutterTextureRegistry>* _Nullable)registry textureId:(int64_t)textureId;
- (void)invalidate;
@end

// currentBuffer + pendingBuffer + two surfaces still owned by Flutter.
static const NSInteger kMetalTexturePoolLimit = 4;

@implementation MetalTexture {
 @public
    id<MTLDevice> device;
    id<MTLCommandQueue> cmdQueue;
    id<MTLTexture> texture;
    mutex mtx;
    // Written by MDK's render thread and read by Flutter's texture thread.
    // Both sides take mtx for the frame hand-off, but the render callback's
    // increment is outside that lock; keep the counter atomic so a 4K/2x
    // hand-off cannot observe a torn revision on ARM64.
    std::atomic<uint64_t> revision;
 @private
    CVPixelBufferRef currentBuffer;
    CVPixelBufferRef pendingBuffer;
    id<MTLCommandBuffer> pendingCommand;
    id<MTLTexture> pendingTexture;
    CVPixelBufferPoolRef bufferPool;
    uint64_t currentRevision;
    uint64_t pendingRevision;
    uint64_t failedRevision;
    BOOL active;
    __weak NSObject<FlutterTextureRegistry>* registry_;
    int64_t textureId_;
}

- (instancetype _Nullable)initWithWidth:(int)width height:(int)height {
    self = [super init];
    if (!self) return nil;
    device = MTLCreateSystemDefaultDevice();
    cmdQueue = [device newCommandQueue];
    auto desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:width height:height mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget;
    texture = [device newTextureWithDescriptor:desc];
    revision.store(0, std::memory_order_relaxed);
    NSDictionary* poolAttributes = @{
        (__bridge id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        (__bridge id)kCVPixelBufferWidthKey: @(width),
        (__bridge id)kCVPixelBufferHeightKey: @(height),
        (__bridge id)kCVPixelBufferMetalCompatibilityKey: @YES,
        (__bridge id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
    if (CVPixelBufferPoolCreate(kCFAllocatorDefault, nullptr,
        (__bridge CFDictionaryRef)poolAttributes, &bufferPool) != kCVReturnSuccess) {
        bufferPool = nullptr;
    }
    active = YES;
    return self;
}

- (void)bindRegistry:(NSObject<FlutterTextureRegistry>* _Nullable)registry textureId:(int64_t)textureId {
    scoped_lock lock(mtx);
    registry_ = registry;
    textureId_ = textureId;
}

- (void)invalidate {
    scoped_lock lock(mtx);
    active = NO;
    registry_ = nil;
}

- (void)dealloc {
    if (currentBuffer) CVPixelBufferRelease(currentBuffer);
    if (pendingBuffer) CVPixelBufferRelease(pendingBuffer);
    if (bufferPool) CVPixelBufferPoolRelease(bufferPool);
}

- (CVPixelBufferRef _Nullable)copyPixelBuffer {
    scoped_lock lock(mtx);
    const auto nextRevision = revision.load(std::memory_order_acquire);
    if (pendingCommand) {
        const auto status = pendingCommand.status;
        if (status == MTLCommandBufferStatusCompleted || status == MTLCommandBufferStatusError) {
            if (status == MTLCommandBufferStatusCompleted && active) {
                if (currentBuffer) CVPixelBufferRelease(currentBuffer);
                currentBuffer = pendingBuffer;
                currentRevision = pendingRevision;
                pendingBuffer = nullptr;
            } else {
                failedRevision = pendingRevision;
            }
            if (pendingBuffer) CVPixelBufferRelease(pendingBuffer);
            pendingBuffer = nullptr;
            pendingCommand = nil;
            pendingTexture = nil;
        }
    }

    // One in-flight blit bounds allocation and queue growth. Completion wakes
    // Flutter again even if playback paused while the copy was outstanding.
    if (active && nextRevision && nextRevision != currentRevision &&
        nextRevision != failedRevision && !pendingCommand) {
        CVPixelBufferRef buffer = nullptr;
        CVReturn result = kCVReturnError;
        if (bufferPool) {
            NSDictionary* allocation = @{
                (__bridge id)kCVPixelBufferPoolAllocationThresholdKey: @(kMetalTexturePoolLimit)
            };
            result = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
                kCFAllocatorDefault, bufferPool,
                (__bridge CFDictionaryRef)allocation, &buffer);
        }
        if (result == kCVReturnWouldExceedAllocationThreshold) {
            // Backpressure: the compositor still owns older frames. Reuse the
            // last completed frame and let the next revision try again.
            failedRevision = nextRevision;
            return currentBuffer ? CVPixelBufferRetain(currentBuffer) : nullptr;
        }
        if (result != kCVReturnSuccess || !buffer) {
            // No pool (unsupported device), an exhausted pool, or a rejected
            // allocation must never freeze video. The original one-shot
            // allocation still makes progress, just without recycling.
            if (buffer) {
                CVPixelBufferRelease(buffer);
                buffer = nullptr;
            }
            NSDictionary* attributes = @{
                (__bridge id)kCVPixelBufferMetalCompatibilityKey: @YES,
                (__bridge id)kCVPixelBufferIOSurfacePropertiesKey: @{}
            };
            result = CVPixelBufferCreate(kCFAllocatorDefault,
                texture.width, texture.height, kCVPixelFormatType_32BGRA,
                (__bridge CFDictionaryRef)attributes, &buffer);
        }
        if (result == kCVReturnSuccess && buffer) {
            auto desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                width:texture.width height:texture.height mipmapped:NO];
            desc.storageMode = MTLStorageModeShared;
            desc.usage = MTLTextureUsageShaderRead;
            auto destination = [device newTextureWithDescriptor:desc
                iosurface:CVPixelBufferGetIOSurface(buffer) plane:0];
            auto command = [cmdQueue commandBuffer];
            auto blit = [command blitCommandEncoder];
            if (destination && command && blit) {
                [blit copyFromTexture:texture sourceSlice:0 sourceLevel:0
                    sourceOrigin:MTLOriginMake(0, 0, 0)
                    sourceSize:MTLSizeMake(texture.width, texture.height, texture.depth)
                    toTexture:destination destinationSlice:0 destinationLevel:0
                    destinationOrigin:MTLOriginMake(0, 0, 0)];
                [blit endEncoding];
                pendingBuffer = buffer;
                pendingTexture = destination;
                pendingRevision = nextRevision;
                pendingCommand = command;
                __weak MetalTexture* weakSelf = self;
                [command addCompletedHandler:^(id<MTLCommandBuffer> completed) {
                    (void)completed;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        MetalTexture* owner = weakSelf;
                        if (!owner) return;
                        NSObject<FlutterTextureRegistry>* registry;
                        int64_t textureId;
                        {
                            scoped_lock callbackLock(owner->mtx);
                            if (!owner->active) return;
                            registry = owner->registry_;
                            textureId = owner->textureId_;
                        }
                        [registry textureFrameAvailable:textureId];
                    });
                }];
                // MDK renderVideo and the blit submit to this same queue;
                // later decoder renders cannot overtake the source read.
                [command commit];
            } else {
                if (blit) [blit endEncoding];
                CVPixelBufferRelease(buffer);
                failedRevision = nextRevision;
            }
        } else {
            if (buffer) CVPixelBufferRelease(buffer);
            failedRevision = nextRevision;
        }
    }
    return currentBuffer ? CVPixelBufferRetain(currentBuffer) : nullptr;
}
@end
