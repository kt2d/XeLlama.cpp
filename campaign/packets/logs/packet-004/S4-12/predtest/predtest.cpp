#include <cstdio>
#include <cstdlib>
int main() {
    static const bool enable = []() {
        const char * LLAMA_RESERVE_TENSOR_LOG = getenv("LLAMA_RESERVE_TENSOR_LOG");
        return LLAMA_RESERVE_TENSOR_LOG != nullptr && LLAMA_RESERVE_TENSOR_LOG[0] != '\0';
    }();
    printf("enable=%d\n", (int)enable);
    return 0;
}
