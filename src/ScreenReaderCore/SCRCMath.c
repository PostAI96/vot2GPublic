#include "ScreenReaderCore.h"

void SCRCMathClearAverage(SCRCMathAverageValue *average) {
    memset(average, 0, sizeof(SCRCMathAverageValue));
}

float SCRCMathGetAverage(SCRCMathAverageValue *average) {
    return average->average;
}

void SCRCMathUpdateAverage(SCRCMathAverageValue *average, float value, unsigned int maxSamples) {
    average->current = value;
    if (maxSamples >= 50) {
        maxSamples = 50;
    }

    unsigned int samples = average->samples + 1;
    float sum = average->sum + value;
    average->samples = samples;
    average->sum = sum;

    int idx = average->fifoIndex;
    if (samples > maxSamples) {
        samples = maxSamples;
        average->samples = maxSamples;
        sum -= average->fifo[idx];
        average->sum = sum;
    }

    average->fifo[idx] = average->current;
    idx += 1;
    if ((unsigned int)idx == maxSamples) {
        idx = 0;
    }
    average->fifoIndex = idx;
    average->average = sum / (float)samples;
}

float SCRCMathGetDistanceBetweenPoints(CGPoint p1, CGPoint p2) {
    return hypotf(p1.x - p2.x, p1.y - p2.y);
}

void SCRCMathGetVectorAndDistanceForPoints(float *vector, float *distance, CGPoint p1, CGPoint p2) {
    float dx = p1.x - p2.x;
    float dy = p1.y - p2.y;
    float absDx = fabsf(dx);
    float absDy = fabsf(dy);

    *distance = hypotf(absDx, absDy);

    float angle;
    if (absDx == 0.0f) {
        angle = 90.0f;
    } else {
        angle = atanf(absDy / absDx) * 57.2957763671875f;
    }

    if (dx < 0.0f) {
        if (dy > 0.0f) {
            angle = (90.0f - angle) + 90.0f;
        } else {
            angle = angle + 180.0f;
        }
    } else {
        if (dy < 0.0f) {
            angle = (90.0f - angle) + 270.0f;
        }
    }

    float prev = *vector;
    float wrapped = angle + floorf(prev / 360.0f) * 360.0f;
    *vector = wrapped;

    if (angle > 270.0f) {
        if (prev > 0.0f && prev < 180.0f) {
            *vector = angle - 360.0f;
        } else if (prev > 360.0f || prev == 0.0f) {
            *vector = angle;
        }
    } else if (angle < 90.0f) {
        if (prev > 180.0f && prev < 360.0f) {
            *vector = wrapped + 360.0f;
        } else if (prev <= 0.0f) {
            *vector = angle;
        }
    }
}
