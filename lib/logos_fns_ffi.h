#pragma once

#ifdef __cplusplus
extern "C" {
#endif

char* logos_fns_dispatch(
    const char* method,
    const char* path_and_query,
    const char* body_json,
    const char* config_json
);

void logos_fns_contract_free_string(char* ptr);

#ifdef __cplusplus
}
#endif
