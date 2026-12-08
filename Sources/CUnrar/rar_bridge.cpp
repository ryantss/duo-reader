// UnRAR source code may be used in any software to handle RAR archives without
// limitations free of charge, but cannot be used to develop RAR (WinRAR)
// compatible archiver and to re-create RAR compression algorithm, which is
// proprietary. Distribution of modified UnRAR source code in separate form or
// as a part of other software is permitted, provided that full text of this
// paragraph, starting from "UnRAR source code" words, is included in license,
// or in documentation if license is not available, and in source code comments
// of resulting package.

#include "comic_rar.h"

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "raros.hpp"
#include "dll.hpp"

namespace {

enum Status {
    kOk = 0,
    kUnreadable = 1,
    kDamaged = 2,
    kEncrypted = 3,
    kTooLarge = 4,
    kMissing = 5
};

const size_t kMaxEntryBytes = 64 * 1024 * 1024;
const unsigned long kMaxDictionaryKB = 64 * 1024;

struct Job {
    std::string want;
    std::vector<uint8_t> bytes;
    bool capture = false;
    int status = kOk;
};

int CALLBACK onUnrar(UINT msg, LPARAM user, LPARAM p1, LPARAM p2) {
    auto *job = reinterpret_cast<Job *>(user);
    if (msg == UCM_NEEDPASSWORD || msg == UCM_NEEDPASSWORDW) {
        if (job != nullptr) {
            job->status = kEncrypted;
        }
        return -1;
    }
    if (msg == UCM_LARGEDICT) {
        if (static_cast<unsigned long>(p1) > kMaxDictionaryKB) {
            if (job != nullptr) {
                job->status = kTooLarge;
            }
            return 0;
        }
        return 1;
    }
    if (msg == UCM_PROCESSDATA && job != nullptr && job->capture && p2 > 0) {
        const auto size = static_cast<size_t>(p2);
        if (job->bytes.size() + size > kMaxEntryBytes) {
            job->status = kTooLarge;
            return -1;
        }
        const auto *data = reinterpret_cast<const uint8_t *>(p1);
        job->bytes.insert(job->bytes.end(), data, data + size);
    }
    return 1;
}

std::string entryName(const RARHeaderDataEx &header) {
    std::string name = header.FileName[0] == '\0' ? std::string() : std::string(header.FileName);
    for (char &character : name) {
        if (character == '\\') {
            character = '/';
        }
    }
    return name;
}

int mapProcess(int result) {
    if (result == ERAR_SUCCESS || result == ERAR_END_ARCHIVE) {
        return kOk;
    }
    if (result == ERAR_MISSING_PASSWORD || result == ERAR_BAD_PASSWORD) {
        return kEncrypted;
    }
    if (result == ERAR_LARGE_DICT) {
        return kTooLarge;
    }
    if (result == ERAR_EOPEN) {
        return kUnreadable;
    }
    return kDamaged;
}

int mapOpen(unsigned int result, unsigned int flags) {
    if (result == ERAR_SUCCESS) {
        if ((flags & ROADF_ENCHEADERS) != 0) {
            return kEncrypted;
        }
        return kOk;
    }
    if (result == ERAR_MISSING_PASSWORD || result == ERAR_BAD_PASSWORD) {
        return kEncrypted;
    }
    if (result == ERAR_EOPEN) {
        return kUnreadable;
    }
    return kDamaged;
}

extern "C" void RARSetDictionaryLimit(HANDLE archive, unsigned long long bytes);

HANDLE openArchive(const char *path, unsigned int mode, int *status, unsigned int *flags) {
    std::string storage(path == nullptr ? "" : path);
    char emptyName[] = "";
    RAROpenArchiveDataEx data;
    std::memset(&data, 0, sizeof(data));
    data.ArcName = storage.empty() ? emptyName : &storage[0];
    data.OpenMode = mode;
    HANDLE handle = RAROpenArchiveEx(&data);
    *status = mapOpen(data.OpenResult, data.Flags);
    if (flags != nullptr) {
        *flags = data.Flags;
    }
    if (handle == nullptr || *status != kOk) {
        if (handle != nullptr) {
            RARCloseArchive(handle);
        }
        return nullptr;
    }
    return handle;
}

}  // namespace

extern "C" {

ComicRarList comic_rar_list(const char *path) {
    ComicRarList list;
    std::memset(&list, 0, sizeof(list));
    if (path == nullptr) {
        list.status = kUnreadable;
        return list;
    }
    int status = kOk;
    HANDLE handle = openArchive(path, RAR_OM_LIST, &status, nullptr);
    if (handle == nullptr) {
        list.status = status;
        return list;
    }
    std::vector<ComicRarItem> items;
    for (;;) {
        RARHeaderDataEx header;
        std::memset(&header, 0, sizeof(header));
        const int headerResult = RARReadHeaderEx(handle, &header);
        if (headerResult == ERAR_END_ARCHIVE) {
            break;
        }
        if (headerResult != ERAR_SUCCESS) {
            status = mapProcess(headerResult);
            break;
        }
        const std::string name = entryName(header);
        char *copied = static_cast<char *>(std::malloc(name.size() + 1));
        if (copied == nullptr) {
            status = kDamaged;
            break;
        }
        std::memcpy(copied, name.data(), name.size());
        copied[name.size()] = '\0';
        ComicRarItem item;
        item.name = copied;
        item.is_directory = (header.Flags & RHDF_DIRECTORY) != 0 ? 1 : 0;
        items.push_back(item);
        const int process = RARProcessFile(handle, RAR_SKIP, nullptr, nullptr);
        if (process != ERAR_SUCCESS) {
            status = mapProcess(process);
            break;
        }
    }
    RARCloseArchive(handle);
    if (status != kOk) {
        for (const auto &item : items) {
            std::free(item.name);
        }
        list.status = status;
        return list;
    }
    if (!items.empty()) {
        auto *buffer = static_cast<ComicRarItem *>(std::malloc(items.size() * sizeof(ComicRarItem)));
        if (buffer == nullptr) {
            for (const auto &item : items) {
                std::free(item.name);
            }
            list.status = kDamaged;
            return list;
        }
        std::memcpy(buffer, items.data(), items.size() * sizeof(ComicRarItem));
        list.items = buffer;
        list.count = items.size();
    }
    list.status = kOk;
    return list;
}

void comic_rar_list_free(ComicRarList list) {
    if (list.items == nullptr) {
        return;
    }
    for (size_t index = 0; index < list.count; ++index) {
        std::free(list.items[index].name);
    }
    std::free(list.items);
}

int comic_rar_extract(const char *path, const char *name, uint8_t **bytes, size_t *length) {
    if (bytes == nullptr || length == nullptr) {
        return kDamaged;
    }
    *bytes = nullptr;
    *length = 0;
    if (path == nullptr || name == nullptr) {
        return kUnreadable;
    }
    int status = kOk;
    unsigned int flags = 0;
    HANDLE handle = openArchive(path, RAR_OM_EXTRACT, &status, &flags);
    if (handle == nullptr) {
        return status;
    }
    RARSetDictionaryLimit(handle, kMaxEntryBytes);
    const bool solid = (flags & ROADF_SOLID) != 0;
    Job job;
    job.want = name;
    RARSetCallback(handle, onUnrar, reinterpret_cast<LPARAM>(&job));
    bool found = false;
    for (;;) {
        RARHeaderDataEx header;
        std::memset(&header, 0, sizeof(header));
        const int headerResult = RARReadHeaderEx(handle, &header);
        if (headerResult == ERAR_END_ARCHIVE) {
            break;
        }
        if (headerResult != ERAR_SUCCESS) {
            status = mapProcess(headerResult);
            break;
        }
        const bool directory = (header.Flags & RHDF_DIRECTORY) != 0;
        const bool match = entryName(header) == job.want;
        const uint64_t unpacked = static_cast<uint64_t>(header.UnpSize) |
                                  (static_cast<uint64_t>(header.UnpSizeHigh) << 32);
        const bool willDecode = match || solid;
        if (willDecode && header.DictSize > kMaxDictionaryKB) {
            status = kTooLarge;
            break;
        }
        if (match && !directory && unpacked > kMaxEntryBytes) {
            status = kTooLarge;
            break;
        }
        job.capture = match;
        const int operation = match ? RAR_TEST : RAR_SKIP;
        const int process = RARProcessFile(handle, operation, nullptr, nullptr);
        job.capture = false;
        if (job.status != kOk) {
            status = job.status;
            break;
        }
        if (process != ERAR_SUCCESS) {
            status = mapProcess(process);
            break;
        }
        if (match) {
            found = true;
            if (!directory && job.bytes.size() != unpacked) {
                status = kDamaged;
            }
            break;
        }
    }
    RARCloseArchive(handle);
    if (status != kOk) {
        return status;
    }
    if (!found) {
        return kMissing;
    }
    auto *buffer = static_cast<uint8_t *>(std::malloc(job.bytes.size() == 0 ? 1 : job.bytes.size()));
    if (buffer == nullptr) {
        return kDamaged;
    }
    if (!job.bytes.empty()) {
        std::memcpy(buffer, job.bytes.data(), job.bytes.size());
    }
    *bytes = buffer;
    *length = job.bytes.size();
    return kOk;
}

void comic_rar_free(uint8_t *bytes) {
    std::free(bytes);
}

}  // extern "C"
