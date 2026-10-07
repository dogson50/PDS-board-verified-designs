#include <string.h>
#include "darknet.h"

/* Independent original Darknet execution, before sigmoid/box decoding. */
void *reference_open(char *cfg, char *weights) {
    network *net = load_network(cfg, weights, 0);
    set_batch_network(net, 1);
    return net;
}
void reference_predict(void *handle, float *input, float *head0, float *head1) {
    network *net = handle;
    network_predict(net, input);
    memcpy(head0, net->layers[15].output, net->layers[15].outputs * sizeof(float));
    memcpy(head1, net->layers[22].output, net->layers[22].outputs * sizeof(float));
}
