/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

	Pass: Temporal Reprojection Anti-Aliasing
	Reference: https://github.com/playdeadgames/temporal

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 1,4 */
layout(location = 0) out vec4 temporalOut;
layout(location = 1) out vec3 clearOut;

#if defined(MOTION_BLUR) || SR_ENABLE
/* RENDERTARGETS: 1,4,8 */
layout(location = 2) out vec2 motionVectorOut;
#endif

//======// Uniform //=============================================================================//

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/universal/Transform.glsl"
#include "/lib/universal/Fetch.glsl"

vec3 CrossClosestFragment(ivec2 texelPos, float screenDepth) {
	vec3 closest = vec3(vec2(texelPos), screenDepth);

	ivec2 t1 = texelPos + ivec2( 1,  1);
	ivec2 t2 = texelPos + ivec2(-1,  1);
	ivec2 t3 = texelPos + ivec2( 1, -1);
	ivec2 t4 = texelPos + ivec2(-1, -1);

	float d1 = loadDepth0(t1);
	float d2 = loadDepth0(t2);
	float d3 = loadDepth0(t3);
	float d4 = loadDepth0(t4);

	closest = closest.z > d1 ? vec3(vec2(t1), d1) : closest;
	closest = closest.z > d2 ? vec3(vec2(t2), d2) : closest;
	closest = closest.z > d3 ? vec3(vec2(t3), d3) : closest;
	closest = closest.z > d4 ? vec3(vec2(t4), d4) : closest;

	#if SR_ENABLE
		closest.xy *= scaledTexelSize;
	#else
		closest.xy *= originTexelSize;
	#endif
	return closest;
}

// Lumiance aware perceptual weight
vec3 perceptualWeight(vec3 colorYCoCg) {
	return colorYCoCg * rcp(1.0 + colorYCoCg.x);
}

vec3 perceptualWeightInv(vec3 colorYCoCg) {
	return colorYCoCg * rcp(1.0 - colorYCoCg.x);
}

vec3 historyClipAABB(vec3 history, vec3 center, vec3 extent) {
	vec3 delta = history - center;
	float maxUnit = maxOf(abs(delta / extent));

	if (maxUnit > 1.0) {
		return center + delta / maxUnit;
	}

	return history;
}

#if RENDER_SCALE_1000X != 1000
    #define loadInput(texel) (texelFetch(colortex3, texel, 0).rgb)
#else
    #define loadInput loadSceneMain
#endif

vec4 TemporalReprojection(vec2 screenUv, vec2 motionVector) {
	ivec2 texel = uvToTexel(screenUv + taaJitter * 0.5);

	vec3 currData = loadInput(texel);
	vec2 previousUv = screenUv + motionVector;

	if (saturate(previousUv) != previousUv) return vec4(YCoCgToRGB(currData), 1.0);

	#ifdef TAA_SHARPEN
		vec4 temporalData = textureCatmullRomFastAntiRing(colortex1, previousUv);
	#else
		vec4 temporalData = texture(colortex1, previousUv);
	#endif

	vec3 prevData = RGBToYCoCg(temporalData.rgb);

	float currLum = currData.x, prevLum = prevData.x;
	float temporalContrast = saturate(abs(currLum - prevLum) / max(currLum, prevLum));

	#ifdef TAA_CLIPPING
		vec3 moment1 = currData;
		vec3 moment2 = currData * currData;

		for (uint i = 0u; i < 8u; ++i) {
			vec3 sampleData = loadInput(texel + offset3x3N[i]);

			moment1 += sampleData;
			moment2 += sampleData * sampleData;
		}
		moment1 *= rcp(9.0);
		moment2 *= rcp(9.0);

		vec3 clipStdDev = sqrt(abs(moment2 - moment1 * moment1)) * TAA_AGGRESSION;

		#if 1
			// Ellipsoid intersection clipping
			prevData -= moment1;
			prevData *= saturate(inversesqrt(sdot(prevData / clipStdDev)));
			prevData += moment1;
		#else
			// AABB clipping
			prevData = historyClipAABB(prevData, moment1, clipStdDev);
		#endif
	#endif

	// Subpixel sharpening
	prevData = mix(prevData, currData, sdot(fract(previousUv * originViewSize) - 0.5) * 0.5);

	float blendWeight = min(++temporalData.a, TAA_MAX_ACCUM_FRAMES);
	blendWeight *= 1.0 + sqr(temporalContrast) * TAA_ANTIFLICKER;

	currData = mix(perceptualWeight(prevData), perceptualWeight(currData), rcp(blendWeight));
	return vec4(YCoCgToRGB(perceptualWeightInv(currData)), temporalData.a);
}

//======// Main //================================================================================//
void main() {
	clearOut = vec3(0.0); // Clear the output buffer for bloom tiles

	ivec2 texelPos = ivec2(gl_FragCoord.xy);

	float screenDepth = loadDepth0(texelPos);
	#if SR_ENABLE
		vec2 screenUv = gl_FragCoord.xy * scaledTexelSize;
	#else
		vec2 screenUv = gl_FragCoord.xy * originTexelSize;
	#endif

	SceneDepth depth = FetchMotionDepth(texelPos, screenDepth);
	#if RENDER_MODE == 1
		vec2 motionUv = screenUv;
		#ifdef TAA_CLOSEST_FRAGMENT
			if (!depth.isLod) {
				vec3 closestScreenPos = CrossClosestFragment(texelPos, screenDepth);
				motionUv = closestScreenPos.xy;
				depth.screenDepth = closestScreenPos.z;
			}
		#endif
		vec2 motionVector = ReprojectScreenPos(motionUv, depth).xy - motionUv;

		#if defined(MOTION_BLUR) || SR_ENABLE
            motionVectorOut = motionVector;
		#endif

		#ifdef TAA_ENABLED
			temporalOut = TemporalReprojection(screenUv, motionVector);
		#else
			temporalOut = vec4(loadInput(texelPos), 1.0);
		#endif
	#else
		ivec2 srcTexel = uvToTexel(screenUv + taaJitter * 0.5);
		temporalOut = vec4(loadInput(srcTexel), 1.0);

		vec2 previousUv = ReprojectScreenPos(screenUv, depth).xy;
		if (distance(previousUv, screenUv) < EPS) {
			vec4 prevData = texture(colortex1, previousUv);

			temporalOut.rgb = mix(prevData.rgb, temporalOut.rgb, rcp(++prevData.a));
			temporalOut.a = prevData.a;
		}
	#endif
}
