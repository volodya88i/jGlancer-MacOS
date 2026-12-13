import Metal

/// The live backdrop's shader (MAC-074, Windows WIN-119), compiled when first needed by the system's Metal framework
/// (no build-time Metal toolchain). Large slow waves of noise in three colors, moved by the bass.
enum LiveBackdropShader {
    /// Matches `Uniforms` in the source below.
    struct Uniforms {
        var size: SIMD2<Float>
        var time: Float
        var bass: Float
        var punch: Float
        var isDark: Float
        var padding: SIMD2<Float> = .zero
        var color0: SIMD4<Float>
        var color1: SIMD4<Float>
        var color2: SIMD4<Float>
        var base: SIMD4<Float>
    }

    @MainActor private static var pipeline: MTLRenderPipelineState?
    @MainActor private static var compiling: Task<MTLRenderPipelineState?, Never>?

    /// The pipeline for `device`, compiled once.
    @MainActor static func pipeline(_ device: MTLDevice, format: MTLPixelFormat) async -> MTLRenderPipelineState? {
        if let pipeline {
            return pipeline
        }
        let task = compiling ?? Task {
            guard let library = try? await device.makeLibrary(source: source, options: nil),
                  let vertex = library.makeFunction(name: "backdrop_vertex"),
                  let fragment = library.makeFunction(name: "backdrop_fragment")
            else { return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = format
            return try? await device.makeRenderPipelineState(descriptor: descriptor)
        }
        compiling = task
        pipeline = await task.value
        return pipeline
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float2 size; float time; float bass; float punch; float isDark; float2 padding;
        float4 color0; float4 color1; float4 color2; float4 base;
    };
    struct VertexOut { float4 position [[position]]; };

    vertex VertexOut backdrop_vertex(uint id [[vertex_id]]) {
        float2 corner = float2((id << 1) & 2, id & 2);
        VertexOut out;
        out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }

    static float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    static float noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), u.x), u.y);
    }

    static float fbm(float2 p) {
        float value = 0.0;
        float amplitude = 0.5;
        for (int octave = 0; octave < 4; octave++) {
            value += amplitude * noise(p);
            p = p * 2.0 + float2(17.0, 9.0);
            amplitude *= 0.5;
        }
        return value;
    }

    static float luminance(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

    fragment float4 backdrop_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 pixel = in.position.xy;
        float2 p = pixel / u.size.y * 1.15;
        float t = u.time;
        float2 q = float2(fbm(p + float2(0.0, 0.31 * t)), fbm(p + float2(5.2, -0.23 * t)));
        float w = 2.4 + 1.6 * u.bass;
        float2 r = float2(fbm(p + w * q + float2(1.7, 9.2) + 0.17 * t), fbm(p + w * q + float2(8.3, 2.8) - 0.13 * t));
        float f = fbm(p + 2.0 * r);
        float ribbon = 0.5 + 0.5 * sin(6.2831853 * (1.4 * f + 0.08 * t));
        float3 color = mix(u.color0.rgb, u.color1.rgb, smoothstep(0.25, 0.75, f));
        color = mix(color, u.color2.rgb, smoothstep(0.3, 0.9, length(r) * ribbon));
        float shape = clamp(1.6 * f * f + 0.35 * ribbon * length(q), 0.0, 1.0);
        shape = mix(shape, 1.0, 0.25 * u.punch);
        float2 centered = (pixel / u.size - 0.5) * 2.0;
        float fade = clamp(1.0 - 0.5 * dot(centered * float2(0.8, 0.9), centered * float2(0.8, 0.9)), 0.0, 1.0);
        float3 base = u.base.rgb;
        float3 result;
        if (u.isDark > 0.5) {
            float cap = 0.03 + 0.02 * u.bass + 0.015 * u.punch;
            float target = cap * mix(0.12, 1.0, shape) * mix(0.35, 1.0, fade);
            result = min(color * (target / max(luminance(color), 0.0001)), float3(0.35));
            result = max(result, base);
        } else {
            result = mix(base, color, 0.55 * shape * fade);
            float floor = 0.72 - 0.06 * u.bass - 0.05 * u.punch;
            float shown = luminance(result);
            if (shown < floor) {
                result = mix(result, base, clamp((floor - shown) / max(luminance(base) - shown, 0.0001), 0.0, 1.0));
            }
        }
        return float4(result, 1.0);
    }
    """
}
