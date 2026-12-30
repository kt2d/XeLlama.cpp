// s701_tokcount.cpp -- [S7-01] exact token count with the production GGUF tokenizer.
// vocab_only load (metadata + vocabulary only, no weights): CPU-only, no GPU context is ever
// created (verified by guards before/after: L0 stays at the ~62 MB baseline, service inactive).
//
// usage: s701_tokcount <model.gguf> <file.txt> [add_special=1]
// stdout: tokens=<n> bytes=<len> add_special=<0|1>
// llama_tokenize semantics (include/llama.h): negative return = number of tokens that would
// have been returned (the buffer here is bytes+16 >= worst-case, so it cannot happen).
// exit: 0 ok | 2 load/IO failure | 3 tokenize failure
#include "llama.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

int main(int argc, char ** argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: s701_tokcount <model.gguf> <file.txt> [add_special=1]\n");
        return 2;
    }
    const int add_special = (argc > 3) ? atoi(argv[3]) : 1;

    FILE * f = fopen(argv[2], "rb");
    if (f == nullptr) {
        fprintf(stderr, "cannot open %s\n", argv[2]);
        return 2;
    }
    std::string text;
    char buf[65536];
    size_t n;
    while ((n = fread(buf, 1, sizeof(buf), f)) > 0) {
        text.append(buf, n);
    }
    fclose(f);

    llama_model_params mp = llama_model_default_params();
    mp.vocab_only   = true;
    // (this fork has no use_mmap field: mmap is a LLAMA_LOAD_MODE_* value; vocab_only loads
    //  metadata + vocabulary only, so the load mode is irrelevant here)
    mp.n_gpu_layers = 0;
    llama_model * m = llama_model_load_from_file(argv[1], mp);
    if (m == nullptr) {
        fprintf(stderr, "vocab_only model load failed: %s\n", argv[1]);
        return 2;
    }
    const llama_vocab * v = llama_model_get_vocab(m);
    if (v == nullptr) {
        fprintf(stderr, "no vocab\n");
        llama_model_free(m);
        return 2;
    }
    int32_t cap = (int32_t) text.size() + 16; // one token per byte is the worst case (+specials)
    std::vector<llama_token> tok(cap);
    const int32_t r = llama_tokenize(v, text.data(), (int32_t) text.size(), tok.data(), cap,
                                     add_special != 0, /*parse_special=*/true);
    if (r < 0) {
        fprintf(stderr, "tokenize failed r=%d (would-be count)\n", r);
        llama_model_free(m);
        return 3;
    }
    printf("tokens=%d bytes=%zu add_special=%d parse_special=1\n", r, text.size(), add_special);
    llama_model_free(m);
    return 0;
}
