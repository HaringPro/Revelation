#if !defined INCLUDE_LIB_SHADOW_CAUSTIC
#define INCLUDE_LIB_SHADOW_CAUSTIC

#include "/lib/water/Optics.glsl"

vec4 ReadWaterShadow(vec2 uv) {
	vec4 data = textureLod(shadowcolor0, uv, 0.0);
	// A fractional face code means the filter footprint straddles a boundary.
	float plane = round(data.a * 255.0) * rcp255;
	bool valid = saturate(uv) == uv && abs(data.a - plane) < EPS;
	return vec4(DecodeWaterShadow(data.rgb), valid ? plane : 1.0);
}

vec4 WaterSlope(vec3 clip) {
	return ReadWaterShadow(ShadowClipToScreenPos(clip).xy);
}

float WaterEdgeFocus(float divergence, float depth) {
	float loss = divergence * depth;
	return 1.0 - 0.5 * loss * inversesqrt(1.0 + loss * loss);
}

float WaterFocus(vec3 clip, vec4 source, float depth, float radius, vec3 lightDir) {
	vec3 axisU = vec3(1.0, 0.0, 0.0);
	vec3 axisV = vec3(0.0, 0.0, 1.0);
	if (source.a == 0.0) {
		// Outside a finite pool the receiver can be dry. Keep the actual caster
		// unless both the water above the receiver and the refracted entry exist.
		vec3 above = clip + WorldToShadowClipDir(vec3(0.0, depth, 0.0));
		vec3 entry = clip + WorldToShadowClipDir(lightDir) * (depth / maxEps(lightDir.y));
		vec4 bent = WaterSlope(entry);
		if (bent.a == 0.0 && WaterSlope(above).a == 0.0) {
			clip = entry;
			source = bent;
		}
	} else if (source.a < 1.5 * rcp255) {
		axisU = vec3(0.0, 1.0, 0.0);
		depth *= abs(shadowDirWorld.x) / maxEps(shadowDirWorld.y);
	} else {
		axisV = vec3(0.0, 1.0, 0.0);
		depth *= abs(shadowDirWorld.z) / maxEps(shadowDirWorld.y);
	}

	// Backtrack and differentiate on the same plane as the wave coordinates.
	float d = depth * inversesqrt(1.0 + sqr(0.5 * WaterSlopeSpread(lightDir) * depth));
	clip -= WorldToShadowClipDir((axisU * source.x + axisV * source.y) * d);

	radius = max(radius, 0.75 * ShadowTexelWidth(clip.xy));
	vec3 dx = WorldToShadowClipDir(axisU * radius);
	vec3 dz = WorldToShadowClipDir(axisV * radius);
	vec4 left  = WaterSlope(clip - dx);
	vec4 right = WaterSlope(clip + dx);
	vec4 back  = WaterSlope(clip - dz);
	vec4 front = WaterSlope(clip + dz);

	// Across a corner or a shoreline only the local divergence is reliable.
	if (vec4(left.a, right.a, back.a, front.a) != vec4(source.a)) {
		return WaterEdgeFocus(source.z, d);
	}

	// Projected area of the beam. Its miss at the receiver broadens the
	// footprint near folds instead of letting the inverse area diverge.
	float scale = 0.5 * d / radius;
	mat2 gradient = mat2(right.xy - left.xy, front.xy - back.xy) * scale;
	float area = determinant(mat2(1.0) + gradient);
	vec2 meanSlope = 0.25 * (left.xy + right.xy + back.xy + front.xy);
	float blur = sqr(0.2) + sdot((meanSlope - source.xy) * (0.8 * scale));
	return inversesqrt((area * area + blur) / (1.0 + blur));
}

vec3 WaterShadowTransmission(vec3 feetPlayerPos, vec2 meanWater, float lightRadius) {
	// Keep the rotating PCF kernel and the normal bias out of the refraction.
	vec3 clip = FeetPlayerToShadowClipPos(feetPlayerPos);
	vec3 receiver = ShadowClipToScreenPos(clip);
	vec4 source = ReadWaterShadow(receiver.xy);
	bool centerWater = IsWaterShadow(source.a);
	float surfaceZ = centerWater ? textureLod(shadowtex0, receiver.xy, 0.0).x : meanWater.x;

	float depth = WaterVerticalDepth(surfaceZ - receiver.z);
	vec3 lightDir = WaterLightDir();
	float lightPath = depth / maxEps(lightDir.y);
	vec3 transmission = FogTransmittance(GetWaterMedium(), lightPath);
	transmission *= 1.0 - WaterFresnel(saturate(shadowDirWorld.y), WATER_IOR);
	if (waterCausticsEnabled) {
		float radius = 0.05 + lightPath * lightRadius / WATER_IOR;
		// A mixed center still receives the water fraction measured by PCF.
		float divergence = DecodeWaterShadow(vec3(meanWater.y)).z;
		transmission *= centerWater ? WaterFocus(clip, source, depth, radius, lightDir) : WaterEdgeFocus(divergence, depth);
	}
	return transmission;
}

#endif // INCLUDE_LIB_SHADOW_CAUSTIC
