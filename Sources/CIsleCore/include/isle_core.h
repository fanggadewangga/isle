#ifndef ISLE_CORE_H
#define ISLE_CORE_H

#ifdef __cplusplus
extern "C" {
#endif

char *isle_clean_url(const char *input);
char *isle_scan_app_leftovers_json(const char *home_dir, const char *bundle_id, const char *app_name);
void isle_free_string(char *ptr);

#ifdef __cplusplus
}
#endif

#endif // ISLE_CORE_H
