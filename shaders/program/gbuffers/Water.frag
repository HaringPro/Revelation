/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 6,7,8,12 */
layout(location = 0) out vec4 albedoOut;
layout(location = 1) out uvec2 materialOut;
layout(location = 2) out vec4 normalOut;
layout(location = 3) out vec4 waterOut;

//======// Uniform //=============================================================================//

uniform sampler2D tex;
uniform sampler2D normals;
uniform sampler2D specular;

#include "/lib/universal/Uniform.glsl"

//======// SSBO //================================================================================//

#include "/lib/universal/SSBO.glsl"

//======// Input //===============================================================================//

in vec4 vertColor;
in vec2 texCoord;
in vec2 lightmap;
flat in uint materialID;

in vec3 feetPlayerPos;

//======// Function //============================================================================//

#include "/lib/universal/Transform.glsl"
#include "/lib/universal/Fetch.glsl"
#include "/lib/universal/Random.glsl"

#define PHYSICS_OCEAN_SUPPORT

#ifdef PHYSICS_OCEAN
	#define PHYSICS_FRAGMENT
	#include "/lib/water/PhysicsOceans.glsl"
#else
	#include "/lib/water/WaterWave.glsl"
#endif

#ifdef RAIN_PUDDLES
	#include "/lib/surface/Ripple.glsl"
#endif

//======// Main //================================================================================//
void main() {
    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        if (any(greaterThanEqual(gl_FragCoord.xy, scaledViewSize))) {
            discard;
        }
    #endif

	// Construct TBN matrix
	vec3 dPlayerPosDx = dFdx(feetPlayerPos);
	vec3 dPlayerPosDy = dFdy(feetPlayerPos);

	vec3 worldGeoNormal = normalize(cross(dPlayerPosDx, dPlayerPosDy));
    normalOut.xy = OctEncodeSnorm(worldGeoNormal);

    vec2 deltaUv1 = dFdx(texCoord);
    vec2 deltaUv2 = dFdy(texCoord);

    vec3 worldTangentPerp = dPlayerPosDy * deltaUv1.x - dPlayerPosDx * deltaUv2.x;
    vec3 worldTangent = normalize(cross(worldTangentPerp, worldGeoNormal));

    vec3 worldBitangentPerp = dPlayerPosDy * deltaUv1.y - dPlayerPosDx * deltaUv2.y;
    vec3 worldBitangent = normalize(cross(worldBitangentPerp, worldGeoNormal));

    mat3 tbnMatrix = mat3(worldTangent, worldBitangent, worldGeoNormal);

    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        deltaUv1 *= renderScale.x;
        deltaUv2 *= renderScale.y;
    #endif

	if (materialID == MAT_WATER) { // water
		ivec2 texelPos = ivec2(gl_FragCoord.xy);
		#ifdef PHYSICS_OCEAN
			WavePixelData wave = physics_wavePixel(physics_localPosition.xz, physics_localWaviness, physics_iterationsNormal, physics_gameTime);

			vec3 worldNormal = wave.normal;
		#else
			vec3 worldPos = FeetPlayerToWorldPos(feetPlayerPos);
			vec3 worldDir = normalize(FeetPlayerToEyePlayerPos(feetPlayerPos));
			vec3 worldNormal = CalculateWaterWorldNormal(worldPos, worldDir, tbnMatrix);
		#endif

		#ifdef RAIN_PUDDLES
			if (RainRipplesActive() && lightmap.y > 0.8) {
				vec2 rippleSlope = RippleSlope(feetPlayerPos, worldGeoNormal) * (saturate(lightmap.y * 5.0 - 4.0) * 0.25);
				worldNormal = normalize(worldNormal + vec3(rippleSlope, 0.0).xzy);
			}
		#endif

		vec2 screenUv = gl_FragCoord.xy * scaledTexelSize;
		vec3 backViewPos = ScreenToViewPos(screenUv, FetchOpaqueDepth(texelPos));
		vec3 backFeetPlayerPos = ViewToFeetPlayerPos(backViewPos);

		vec2 encodedNormal = OctEncodeSnorm(worldNormal);
		normalOut.zw = encodedNormal;

        float waterDepth = distance(feetPlayerPos, backFeetPlayerPos) * rcp255;
		waterOut = vec4(waterDepth, Pack2x8(encodedNormal * 0.5 + 0.5), 0.0, 1.0);
	} else {
		albedoOut = textureGrad(tex, texCoord, deltaUv1, deltaUv2) * vertColor;

		if (albedoOut.a < alphaTestRef) discard;

		#if defined MC_NORMAL_MAP
			vec3 tangentNormal = textureGrad(normals, texCoord, deltaUv1, deltaUv2).rgb;
			DecodeNormalTex(tangentNormal);
			vec3 worldNormal = tbnMatrix * tangentNormal;
		#else
            vec3 worldNormal = worldGeoNormal;
		#endif

		normalOut.zw = OctEncodeSnorm(worldNormal);
		waterOut = vec4(0.0);
	}

	materialOut.x = Pack2x8U(lightmap);
	materialOut.y = materialID;
}
