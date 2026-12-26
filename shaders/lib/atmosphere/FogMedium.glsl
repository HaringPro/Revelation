#if !defined INCLUDE_LIB_ATMOSPHERE_FOG_MEDIUM
#define INCLUDE_LIB_ATMOSPHERE_FOG_MEDIUM

// Coefficients per block in linear Rec.2020.
struct FogMedium {
    vec3 extinction;
    vec3 scattering;
};

vec3 FogTransmittance(FogMedium medium, float pathLength) {
    return exp(-medium.extinction * pathLength);
}

vec3 IntegrateFogStep(FogMedium medium, float stepLength, inout vec3 transmittance) {
    vec3 stepTransmittance = FogTransmittance(medium, stepLength);
    vec3 integral = transmittance * oms(stepTransmittance) / maxEps(medium.extinction);
    transmittance *= stepTransmittance;
    return integral;
}

#endif // INCLUDE_LIB_ATMOSPHERE_FOG_MEDIUM
