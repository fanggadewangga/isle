#ifndef ISLE_CORE_H
#define ISLE_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

char *isle_clean_url(const char *input);
char *isle_scan_app_leftovers_json(const char *home_dir, const char *bundle_id, const char *app_name);
int64_t isle_clipboard_upsert(const char *data_dir, const char *text, const char *source_app, uint32_t max_history);
char *isle_clipboard_list_json(const char *data_dir, const char *query, uint32_t limit);
int64_t isle_clipboard_clear_all(const char *data_dir);
void isle_free_string(char *ptr);

#ifdef __cplusplus
}
#endif

#endif // ISLE_CORE_H
