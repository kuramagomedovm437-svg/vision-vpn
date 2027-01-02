#import "libvpnengine.h"
#include <stdint.h>

// Declared here as well so Swift sees the memory helpers even if the
// generated Go header is cached from an older build.
int vpn_engine_set_memory_limit(long long limit);
int vpn_engine_free_memory(void);
int vpn_engine_set_include_all_networks(int enabled);
long long vpn_engine_log_count(void);
