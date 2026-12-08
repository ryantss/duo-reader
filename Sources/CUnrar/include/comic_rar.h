#ifndef COMIC_RAR_H
#define COMIC_RAR_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ComicRarItem {
    char *name;
    int is_directory;
} ComicRarItem;

typedef struct ComicRarList {
    ComicRarItem *items;
    size_t count;
    int status;
} ComicRarList;

ComicRarList comic_rar_list(const char *path);
void comic_rar_list_free(ComicRarList list);
int comic_rar_extract(const char *path, const char *name, uint8_t **bytes, size_t *length);
void comic_rar_free(uint8_t *bytes);

#ifdef __cplusplus
}
#endif

#endif
