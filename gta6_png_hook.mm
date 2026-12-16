#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdlib.h>

static id<MTLDevice> gMetalDevice = nil;
static NSMutableDictionary<NSString *, id<MTLTexture>> *gTextureCache = nil;

static void ensureMetalReady(void) {
    if (!gMetalDevice) {
        gMetalDevice = MTLCreateSystemDefaultDevice();
    }
    if (!gTextureCache) {
        gTextureCache = [[NSMutableDictionary alloc] init];
    }
}

extern "C" {

__attribute__((visibility("default")))
const char* gta6_png_hook_version(void) {
    return "GTA6-PNG-Hook-iOS-Metal-1.0";
}

__attribute__((visibility("default")))
void* load_png_texture(const char* filePath, int* outWidth, int* outHeight) {
    if (!filePath || filePath[0] == '\0') return NULL;

    @autoreleasepool {
        ensureMetalReady();
        if (!gMetalDevice) return NULL;

        NSString *nsPath = [NSString stringWithUTF8String:filePath];
        if (!nsPath) return NULL;

        id<MTLTexture> cached = gTextureCache[nsPath];
        if (cached) {
            if (outWidth)  *outWidth  = (int)cached.width;
            if (outHeight) *outHeight = (int)cached.height;
            return (__bridge void *)cached;
        }

        if (![[NSFileManager defaultManager] fileExistsAtPath:nsPath]) {
            return NULL;
        }

        NSURL *fileURL = [NSURL fileURLWithPath:nsPath];
        CGImageSourceRef imgSource = CGImageSourceCreateWithURL((__bridge CFURLRef)fileURL, NULL);
        if (!imgSource) return NULL;

        CGImageRef cgImage = CGImageSourceCreateImageAtIndex(imgSource, 0, NULL);
        CFRelease(imgSource);
        if (!cgImage) return NULL;

        size_t width  = CGImageGetWidth(cgImage);
        size_t height = CGImageGetHeight(cgImage);
        if (width == 0 || height == 0) {
            CGImageRelease(cgImage);
            return NULL;
        }

        size_t bytesPerRow = width * 4;
        uint8_t *rgbaData = (uint8_t *)calloc(height * bytesPerRow, 1);
        if (!rgbaData) {
            CGImageRelease(cgImage);
            return NULL;
        }

        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        uint32_t bitmapInfo = (uint32_t)kCGImageAlphaPremultipliedLast | (uint32_t)kCGBitmapByteOrder32Big;
        CGContextRef ctx = CGBitmapContextCreate(
            rgbaData,
            width,
            height,
            8,
            bytesPerRow,
            colorSpace,
            bitmapInfo
        );
        CGColorSpaceRelease(colorSpace);

        if (!ctx) {
            free(rgbaData);
            CGImageRelease(cgImage);
            return NULL;
        }

        CGContextClearRect(ctx, CGRectMake(0, 0, width, height));
        CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), cgImage);
        CGContextRelease(ctx);
        CGImageRelease(cgImage);

        size_t pixelCount = width * height;
        for (size_t i = 0; i < pixelCount; i++) {
            uint8_t *px = rgbaData + (i * 4);
            uint8_t a = px[3];
            if (a > 0 && a < 255) {
                px[0] = (uint8_t)MIN(255, ((int)px[0] * 255) / a);
                px[1] = (uint8_t)MIN(255, ((int)px[1] * 255) / a);
                px[2] = (uint8_t)MIN(255, ((int)px[2] * 255) / a);
            }
        }

        MTLTextureDescriptor *desc = [MTLTextureDescriptor
            texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                       width:width
                                      height:height
                                   mipmapped:NO];
        desc.usage = MTLTextureUsageShaderRead;

        id<MTLTexture> texture = [gMetalDevice newTextureWithDescriptor:desc];
        if (!texture) {
            free(rgbaData);
            return NULL;
        }

        MTLRegion region = MTLRegionMake2D(0, 0, width, height);
        [texture replaceRegion:region mipmapLevel:0 withBytes:rgbaData bytesPerRow:bytesPerRow];
        free(rgbaData);

        gTextureCache[nsPath] = texture;
        if (outWidth)  *outWidth  = (int)width;
        if (outHeight) *outHeight = (int)height;

        return (__bridge void *)texture;
    }
}

__attribute__((visibility("default")))
void free_png_texture(const char* filePath) {
    if (!filePath || !gTextureCache) return;
    @autoreleasepool {
        NSString *nsPath = [NSString stringWithUTF8String:filePath];
        if (nsPath) {
            [gTextureCache removeObjectForKey:nsPath];
        }
    }
}

__attribute__((visibility("default")))
void clear_all_png_textures(void) {
    if (!gTextureCache) return;
    @autoreleasepool {
        [gTextureCache removeAllObjects];
    }
}

}
