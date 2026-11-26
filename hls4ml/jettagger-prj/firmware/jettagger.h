#ifndef JETTAGGER_H_
#define JETTAGGER_H_

#include "ap_fixed.h"
#include "ap_int.h"
#include "hls_stream.h"

#include "defines.h"

// Prototype of top level function for C-synthesis
void jettagger(
    input_t input1[N_INPUT_1_1],
    result_t layer9_out[N_LAYER_8]
);

#endif
