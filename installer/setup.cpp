// PWE_Setup v2 - графический установщик/удалятор/чистильщик клиентского модпака Palworld Extended (Aurora).
// Окно на Win32 + GDI+ (слоёное, с прозрачностью и скруглением), без консоли. Вся логика (копирование, бэкап,
// манифест, длинные пути >260, очистка папки игры до ванильного состояния) - внутри.
// Тихий режим для тестов: PWE_Setup.exe /install|/online|/update|/uninstall|/clean|/check /game "путь" [/payload "путь"] [/repo "url"] [/log "файл"] /quiet
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <windowsx.h>
#include <objidl.h>
#include <gdiplus.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <shellapi.h>
#include <tlhelp32.h>
#include <string>
#include <vector>
#include <set>
#include <thread>
#include <mutex>
#include <functional>
#include <algorithm>
#include <cstdio>
#include <cmath>
#include <stdexcept>
#include <io.h>
#include <fcntl.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <map>
#include <atomic>
#include "repo_config.h"
#include "miniz.h"

using namespace Gdiplus;

#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "uuid.lib")
#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "bcrypt.lib")

// ------------------------------------------------------------------ общие данные
static std::wstring g_exeDir;          // папка, где лежит PWE_Setup.exe (там же payload/)
static std::wstring g_logPath;         // install_log.txt
static std::mutex   g_logMx;
static std::mutex   g_logFileMx;      // запись в файл лога из нескольких потоков
static std::vector<std::wstring> g_logLines;
static bool g_quiet = false;
static bool g_logStarted = false;
static float g_scale = 1.0f;           // масштаб по DPI (1.0 = 96 dpi)
static bool g_pendingLauncherUpdate = false;   // PWE_Setup.exe.new ждёт подмены при выходе

static inline float S(float v) { return v * g_scale; }

static std::wstring NowStamp(bool fileSafe)
{
    SYSTEMTIME st; GetLocalTime(&st);
    wchar_t b[32];
    if (fileSafe) swprintf_s(b, L"%04d%02d%02d_%02d%02d%02d", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
    else          swprintf_s(b, L"%04d-%02d-%02d %02d:%02d:%02d", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
    return b;
}

static std::string WideToUtf8(const std::wstring& w)
{
    if (w.empty()) return "";
    int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), &s[0], n, nullptr, nullptr);
    return s;
}
static std::wstring Utf8ToWide(const std::string& s)
{
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), &w[0], n);
    return w;
}

static void OutLine(const std::string& s)
{
    std::string line = s + "\n";
    HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
    if (h && h != INVALID_HANDLE_VALUE && h != (HANDLE)0xFFFFFFFF)
    {
        DWORD wr = 0;
        if (WriteFile(h, line.data(), (DWORD)line.size(), &wr, nullptr)) return;
    }
    printf("%s", line.c_str());
    fflush(stdout);
}

static void Log(const std::wstring& m)
{
    std::wstring line = NowStamp(false) + L" " + m;
    {
        std::lock_guard<std::mutex> lk(g_logMx);
        g_logLines.push_back(line);
        if (g_logLines.size() > 400) g_logLines.erase(g_logLines.begin());
    }
    std::lock_guard<std::mutex> lkFile(g_logFileMx);
    FILE* f = nullptr;
    if (_wfopen_s(&f, g_logPath.c_str(), g_logStarted ? L"ab" : L"wb") == 0 && f)
    {
        if (!g_logStarted) { const unsigned char bom[3] = { 0xEF, 0xBB, 0xBF }; fwrite(bom, 1, 3, f); g_logStarted = true; }
        std::string u = WideToUtf8(line) + "\r\n";
        fwrite(u.data(), 1, u.size(), f);
        fclose(f);
    }
}

// ------------------------------------------------------------------ пути (длинные >260 через \\?\)
static std::wstring LPth(const std::wstring& p)
{
    if (p.empty()) return p;
    if (p.rfind(L"\\\\?\\", 0) == 0) return p;
    std::wstring q = p;
    for (auto& c : q) if (c == L'/') c = L'\\';
    if (q.size() >= 2 && q[0] == L'\\' && q[1] == L'\\') return L"\\\\?\\UNC\\" + q.substr(2);
    return L"\\\\?\\" + q;
}
static bool FileExistsL(const std::wstring& p)
{
    DWORD a = GetFileAttributesW(LPth(p).c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}
static bool DirExistsL(const std::wstring& p)
{
    DWORD a = GetFileAttributesW(LPth(p).c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}
static bool DirCreate(const std::wstring& p)
{
    if (p.empty()) return false;
    if (DirExistsL(p)) return true;
    size_t pos = p.find_last_of(L"\\/");
    if (pos != std::wstring::npos && pos > 0)
    {
        std::wstring parent = p.substr(0, pos);
        if (!(parent.size() == 2 && parent[1] == L':')) DirCreate(parent);
    }
    if (CreateDirectoryW(LPth(p).c_str(), nullptr)) return true;
    return GetLastError() == ERROR_ALREADY_EXISTS;
}
static bool CopyLong(const std::wstring& src, const std::wstring& dst)
{
    if (!FileExistsL(src)) return false;
    return CopyFileW(LPth(src).c_str(), LPth(dst).c_str(), FALSE) != 0;
}
static std::wstring ParentDir(const std::wstring& p)
{
    size_t pos = p.find_last_of(L"\\/");
    return pos == std::wstring::npos ? L"" : p.substr(0, pos);
}
static std::wstring JoinPath(const std::wstring& a, const std::wstring& b)
{
    if (a.empty()) return b;
    if (a.back() == L'\\' || a.back() == L'/') return a + b;
    return a + L"\\" + b;
}
static std::wstring Lower(std::wstring s) { for (auto& c : s) c = towlower(c); return s; }
static bool EndsWithI(const std::wstring& s, const std::wstring& suf)
{
    if (s.size() < suf.size()) return false;
    return _wcsicmp(s.c_str() + s.size() - suf.size(), suf.c_str()) == 0;
}
static std::wstring Trim(const std::wstring& s)
{
    size_t a = 0, b = s.size();
    while (a < b && (s[a] == L' ' || s[a] == L'\t' || s[a] == L'\r' || s[a] == L'\n')) a++;
    while (b > a && (s[b - 1] == L' ' || s[b - 1] == L'\t' || s[b - 1] == L'\r' || s[b - 1] == L'\n')) b--;
    return s.substr(a, b - a);
}
static std::wstring CleanPath(std::wstring p)
{
    p = Trim(p);
    if (p.size() >= 2 && p.front() == L'"' && p.back() == L'"') p = p.substr(1, p.size() - 2);
    while (p.size() > 3 && (p.back() == L'\\' || p.back() == L'/')) p.pop_back();
    for (auto& c : p) if (c == L'/') c = L'\\';
    if (p.size() >= 2 && p[1] == L':' && p[0] >= L'a' && p[0] <= L'z') p[0] = (wchar_t)(p[0] - 32);   // c: -> C:
    return p;
}

static bool ReadAllBytes(const std::wstring& p, std::string& out)
{
    out.clear();
    HANDLE h = CreateFileW(LPth(p).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz{}; GetFileSizeEx(h, &sz);
    if (sz.QuadPart > 0 && sz.QuadPart < (64LL << 20)) { out.resize((size_t)sz.QuadPart); DWORD rd = 0; ReadFile(h, &out[0], (DWORD)out.size(), &rd, nullptr); out.resize(rd); }
    CloseHandle(h);
    return true;
}
static bool WriteAllBytes(const std::wstring& p, const std::string& data)
{
    HANDLE h = CreateFileW(LPth(p).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    DWORD wr = 0; BOOL ok = WriteFile(h, data.data(), (DWORD)data.size(), &wr, nullptr); CloseHandle(h);
    return ok && wr == data.size();
}
static std::wstring ReadAllTextUtf8(const std::wstring& p)
{
    std::string b; if (!ReadAllBytes(p, b)) return L"";
    if (b.size() >= 3 && (unsigned char)b[0] == 0xEF && (unsigned char)b[1] == 0xBB && (unsigned char)b[2] == 0xBF) b.erase(0, 3);
    return Utf8ToWide(b);
}

static void EnumFilesRec(const std::wstring& dir, const std::wstring& relBase, std::vector<std::pair<std::wstring, std::wstring>>& out)
{
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(LPth(JoinPath(dir, L"*")).c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do
    {
        if (!wcscmp(fd.cFileName, L".") || !wcscmp(fd.cFileName, L"..")) continue;
        std::wstring full = JoinPath(dir, fd.cFileName);
        std::wstring rel = relBase.empty() ? std::wstring(fd.cFileName) : relBase + L"\\" + fd.cFileName;
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) EnumFilesRec(full, rel, out);
        else out.push_back({ full, rel });
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

static long long FileSizeL(const std::wstring& p)
{
    WIN32_FILE_ATTRIBUTE_DATA d{};
    if (!GetFileAttributesExW(LPth(p).c_str(), GetFileExInfoStandard, &d)) return -1;
    return ((long long)d.nFileSizeHigh << 32) | d.nFileSizeLow;
}

// ------------------------------------------------------------------ поиск игры
static std::wstring RegStr(HKEY root, const wchar_t* sub, const wchar_t* val)
{
    wchar_t buf[1024]; DWORD sz = sizeof(buf); DWORD type = 0;
    if (RegGetValueW(root, sub, val, RRF_RT_REG_SZ, &type, buf, &sz) == ERROR_SUCCESS) return buf;
    return L"";
}
static bool LooksLikeGameDir(const std::wstring& d)
{
    return !d.empty() && FileExistsL(JoinPath(d, L"Pal\\Binaries\\Win64\\Palworld-Win64-Shipping.exe"));
}
static std::wstring FindPalworld(const std::wstring& hint)
{
    std::vector<std::wstring> cands;
    if (!hint.empty()) cands.push_back(CleanPath(hint));
    std::wstring steam = RegStr(HKEY_CURRENT_USER, L"Software\\Valve\\Steam", L"SteamPath");
    if (steam.empty()) steam = RegStr(HKEY_LOCAL_MACHINE, L"SOFTWARE\\WOW6432Node\\Valve\\Steam", L"InstallPath");
    if (steam.empty()) steam = RegStr(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Valve\\Steam", L"InstallPath");
    if (!steam.empty())
    {
        steam = CleanPath(steam);
        cands.push_back(JoinPath(steam, L"steamapps\\common\\Palworld"));
        std::string vdf;
        if (ReadAllBytes(JoinPath(steam, L"steamapps\\libraryfolders.vdf"), vdf))
        {
            size_t pos = 0;
            while ((pos = vdf.find("\"path\"", pos)) != std::string::npos)
            {
                size_t q1 = vdf.find('"', pos + 6); if (q1 == std::string::npos) break;
                size_t q2 = vdf.find('"', q1 + 1); if (q2 == std::string::npos) break;
                std::wstring w = Utf8ToWide(vdf.substr(q1 + 1, q2 - q1 - 1));
                std::wstring u;
                for (size_t i = 0; i < w.size(); i++) { if (w[i] == L'\\' && i + 1 < w.size() && w[i + 1] == L'\\') { u += L'\\'; i++; } else u += w[i]; }
                if (!u.empty()) cands.push_back(JoinPath(CleanPath(u), L"steamapps\\common\\Palworld"));
                pos = q2 + 1;
            }
        }
    }
    const wchar_t* fixed[] = {
        L"C:\\Program Files (x86)\\Steam\\steamapps\\common\\Palworld",
        L"C:\\Program Files\\Steam\\steamapps\\common\\Palworld",
        L"D:\\Steam\\steamapps\\common\\Palworld",
        L"D:\\SteamLibrary\\steamapps\\common\\Palworld",
        L"E:\\Steam\\steamapps\\common\\Palworld",
        L"E:\\SteamLibrary\\steamapps\\common\\Palworld",
        L"F:\\SteamLibrary\\steamapps\\common\\Palworld",
        L"G:\\SteamLibrary\\steamapps\\common\\Palworld",
        L"C:\\SteamLibrary\\steamapps\\common\\Palworld",
        L"C:\\Games\\Steam\\steamapps\\common\\Palworld",
        L"D:\\Games\\Steam\\steamapps\\common\\Palworld",
    };
    for (auto* f : fixed) cands.push_back(f);
    for (auto& c : cands)
    {
        std::wstring cc = CleanPath(c);
        if (LooksLikeGameDir(cc)) return cc;
    }
    return L"";
}

static bool IsGameRunning()
{
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W pe{}; pe.dwSize = sizeof(pe);
    bool found = false;
    if (Process32FirstW(snap, &pe))
        do { if (_wcsicmp(pe.szExeFile, L"Palworld-Win64-Shipping.exe") == 0) { found = true; break; } } while (Process32NextW(snap, &pe));
    CloseHandle(snap);
    return found;
}

static bool GameDirWritable(const std::wstring& gameDir)
{
    std::wstring t = JoinPath(gameDir, L"Pal\\_pwe_write_test.tmp");
    HANDLE h = CreateFileW(LPth(t).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    CloseHandle(h);
    return true;
}


// ------------------------------------------------------------------ установка / удаление / очистка
struct Reporter
{
    std::function<void(const std::wstring&)> status;
    std::function<void(int, int)> progress;   // done, total; total <= 0 -> спрятать полосу
    std::function<void(const std::wstring&)> info;   // строка «сколько скачано/установлено» справа от статуса
};
struct WorkerResult { bool ok = false; std::wstring title, msg; };

struct KeyFile { const wchar_t* rel; long long size; };
static const KeyFile kKeyFiles[] = {
    { L"Pal\\Binaries\\Win64\\dwmapi.dll", 279552 },
    { L"Pal\\Binaries\\Win64\\ue4ss\\UE4SS.dll", 20713984 },
    { L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\PalboxUI\\dlls\\main.dll", 896512 },
    { L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\PalworldExtended\\Scripts\\main.lua", 0 },
    { L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\HUDLocator\\Scripts\\main.lua", 0 },
};

static std::wstring ExePath()
{
    wchar_t buf[1024]; DWORD n = GetModuleFileNameW(nullptr, buf, 1024); return std::wstring(buf, n);
}

// временная папка (запуск из окна архива / из Temp) - payload рядом не окажется
static bool RunningFromTemp()
{
    std::wstring d = Lower(g_exeDir);
    return d.find(L"\\appdata\\local\\temp\\") != std::wstring::npos || d.find(L"\\temp\\temp") != std::wstring::npos;
}

static void ApplyPendingLauncherUpdate()
{
    if (!g_pendingLauncherUpdate) return;
    std::wstring exe = ExePath(), newExe = JoinPath(g_exeDir, L"PWE_Setup.exe.new"), oldExe = exe + L".old";
    g_pendingLauncherUpdate = false;
    if (!FileExistsL(newExe)) return;
    DeleteFileW(LPth(oldExe).c_str());
    if (MoveFileExW(LPth(exe).c_str(), LPth(oldExe).c_str(), MOVEFILE_REPLACE_EXISTING) &&
        MoveFileExW(LPth(newExe).c_str(), LPth(exe).c_str(), MOVEFILE_REPLACE_EXISTING))
        DeleteFileW(LPth(oldExe).c_str());
}

static std::set<std::wstring> LoadManifest(const std::wstring& manifestPath)
{
    std::set<std::wstring> s;
    std::wstring t = ReadAllTextUtf8(manifestPath);
    size_t i = 0;
    while (i <= t.size())
    {
        size_t j = t.find(L'\n', i);
        if (j == std::wstring::npos) j = t.size();
        std::wstring l = Trim(t.substr(i, j - i));
        if (!l.empty()) s.insert(l);
        i = j + 1;
    }
    return s;
}
static bool SaveManifest(const std::wstring& manifestPath, const std::set<std::wstring>& s)
{
    std::vector<std::wstring> v(s.begin(), s.end());
    std::sort(v.begin(), v.end(), [](const std::wstring& a, const std::wstring& b) { return _wcsicmp(a.c_str(), b.c_str()) < 0; });
    std::string out = "\xEF\xBB\xBF";
    for (auto& l : v) out += WideToUtf8(l) + "\r\n";
    return WriteAllBytes(manifestPath, out);
}

// ------------------------------------------------------------------ сеть, SHA-256, манифест обновлений
#ifndef PWE_DEFAULT_REPO
#define PWE_DEFAULT_REPO L"https://raw.githubusercontent.com/OWNER/PalworldExtended/main/"
#endif
static const wchar_t* kAppVersion = L"2.2.4";
static std::wstring g_repoBase = PWE_DEFAULT_REPO;

static std::wstring FmtSize(long long bytes)
{
    wchar_t b[64];
    if (bytes < 0) bytes = 0;
    if (bytes < 1024) swprintf_s(b, L"%lld Б", bytes);
    else if (bytes < 1024 * 1024) swprintf_s(b, L"%.1f КБ", bytes / 1024.0);
    else if (bytes < 1024LL * 1024 * 1024) swprintf_s(b, L"%.1f МБ", bytes / 1048576.0);
    else swprintf_s(b, L"%.2f ГБ", bytes / 1073741824.0);
    return b;
}

static int CmpVer(const std::wstring& a, const std::wstring& b)
{
    int pa[4] = {}, pb[4] = {};
    auto parse = [](const std::wstring& s, int* out)
    {
        int i = 0; size_t pos = 0;
        while (i < 4 && pos <= s.size())
        {
            size_t d = s.find(L'.', pos);
            if (d == std::wstring::npos) d = s.size();
            out[i++] = _wtoi(s.substr(pos, d - pos).c_str());
            pos = d + 1;
        }
    };
    parse(a, pa); parse(b, pb);
    for (int i = 0; i < 4; i++) if (pa[i] != pb[i]) return pa[i] < pb[i] ? -1 : 1;
    return 0;
}

static std::wstring UrlEncodePath(const std::wstring& path)
{
    std::string u = WideToUtf8(path);
    static const char* hex = "0123456789ABCDEF";
    std::string o;
    for (unsigned char c : u)
    {
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~' || c == '/') o += (char)c;
        else { o += '%'; o += hex[c >> 4]; o += hex[c & 15]; }
    }
    return Utf8ToWide(o);
}

// HTTP GET (WinHTTP): редиректы, таймауты, потоковая отдача через sink
static bool HttpGetTo(const std::wstring& urlIn, std::wstring& err, const std::function<bool(const char*, size_t)>& sink,
                      long long* outTotal = nullptr, const std::function<void(long long, long long)>& prog = nullptr, int timeoutMs = 20000)
{
    HINTERNET hSession = WinHttpOpen(L"PWE_Setup/2.2", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) hSession = WinHttpOpen(L"PWE_Setup/2.2", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) { err = L"WinHttpOpen: " + std::to_wstring(GetLastError()); return false; }
    WinHttpSetTimeouts(hSession, timeoutMs, timeoutMs, timeoutMs, timeoutMs);
    std::wstring url = urlIn;
    bool ok = false;
    for (int hop = 0; hop < 6; hop++)
    {
        URL_COMPONENTS uc{}; uc.dwStructSize = sizeof(uc);
        wchar_t host[256] = {}, path[8192] = {};
        uc.lpszHostName = host; uc.dwHostNameLength = 255;
        uc.lpszUrlPath = path; uc.dwUrlPathLength = 8191;
        if (!WinHttpCrackUrl(url.c_str(), (DWORD)url.size(), 0, &uc)) { err = L"неверный URL"; break; }
        bool https = (uc.nScheme == INTERNET_SCHEME_HTTPS);
        HINTERNET hConn = WinHttpConnect(hSession, host, uc.nPort, 0);
        if (!hConn) { err = L"нет соединения с " + std::wstring(host); break; }
        HINTERNET hReq = WinHttpOpenRequest(hConn, L"GET", path, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, https ? WINHTTP_FLAG_SECURE : 0);
        if (!hReq) { err = L"ошибка запроса"; WinHttpCloseHandle(hConn); break; }
        bool sent = WinHttpSendRequest(hReq, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) && WinHttpReceiveResponse(hReq, nullptr);
        if (!sent)
        {
            DWORD e = GetLastError();
            err = L"сеть недоступна (" + std::to_wstring(e) + L")";
            WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn); break;
        }
        DWORD status = 0, sz = sizeof(status);
        WinHttpQueryHeaders(hReq, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &status, &sz, WINHTTP_NO_HEADER_INDEX);
        if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308)
        {
            wchar_t loc[4096] = {}; DWORD lsz = sizeof(loc);
            if (WinHttpQueryHeaders(hReq, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX, loc, &lsz, WINHTTP_NO_HEADER_INDEX))
            {
                std::wstring L = loc;
                if (L.rfind(L"http", 0) != 0)
                {
                    std::wstring base = std::wstring(https ? L"https://" : L"http://") + host;
                    if (uc.nPort != (https ? 443 : 80)) base += L":" + std::to_wstring(uc.nPort);
                    if (L.empty() || L[0] != L'/') L = L"/" + L;
                    L = base + L;
                }
                url = L;
                WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
                continue;
            }
        }
        if (status != 200) { err = L"HTTP " + std::to_wstring(status); WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn); break; }
        long long total = -1;
        {
            wchar_t cl[64] = {}; DWORD clsz = sizeof(cl);
            if (WinHttpQueryHeaders(hReq, WINHTTP_QUERY_CONTENT_LENGTH, WINHTTP_HEADER_NAME_BY_INDEX, cl, &clsz, WINHTTP_NO_HEADER_INDEX)) total = _wtoi64(cl);
        }
        if (outTotal) *outTotal = total;
        long long got = 0;
        std::vector<char> buf(65536);
        for (;;)
        {
            DWORD rd = 0;
            if (!WinHttpReadData(hReq, buf.data(), (DWORD)buf.size(), &rd)) { err = L"обрыв соединения"; break; }
            if (rd == 0) { ok = true; break; }
            if (!sink(buf.data(), rd)) { err = L"ошибка записи на диск"; break; }
            got += rd;
            if (prog) prog(got, total);
        }
        WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
        break;
    }
    WinHttpCloseHandle(hSession);
    return ok;
}

static bool HttpGetString(const std::wstring& url, std::string& out, std::wstring& err, int timeoutMs = 15000)
{
    out.clear();
    return HttpGetTo(url, err, [&](const char* d, size_t n) { if (out.size() + n > (8u << 20)) return false; out.append(d, n); return true; }, nullptr, nullptr, timeoutMs);
}

// SHA-256 (BCrypt)
static bool Sha256Bytes(const void* data, size_t len, std::string& hexOut)
{
    BCRYPT_ALG_HANDLE hAlg = nullptr;
    if (BCryptOpenAlgorithmProvider(&hAlg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) return false;
    DWORD objLen = 0, cb = 0, hashLen = 0;
    BCryptGetProperty(hAlg, BCRYPT_OBJECT_LENGTH, (PUCHAR)&objLen, sizeof(objLen), &cb, 0);
    BCryptGetProperty(hAlg, BCRYPT_HASH_LENGTH, (PUCHAR)&hashLen, sizeof(hashLen), &cb, 0);
    std::vector<UCHAR> obj(objLen), hash(hashLen);
    BCRYPT_HASH_HANDLE hHash = nullptr;
    bool ok = false;
    if (BCryptCreateHash(hAlg, &hHash, obj.data(), objLen, nullptr, 0, 0) == 0)
    {
        const UCHAR* p = (const UCHAR*)data;
        size_t left = len;
        bool hok = true;
        while (left > 0)
        {
            ULONG chunk = (ULONG)(left > (1u << 30) ? (1u << 30) : left);
            if (BCryptHashData(hHash, (PUCHAR)p, chunk, 0) != 0) { hok = false; break; }
            p += chunk; left -= chunk;
        }
        if (hok && BCryptFinishHash(hHash, hash.data(), hashLen, 0) == 0)
        {
            static const char* hx = "0123456789abcdef";
            hexOut.clear();
            for (DWORD i = 0; i < hashLen; i++) { hexOut += hx[hash[i] >> 4]; hexOut += hx[hash[i] & 15]; }
            ok = true;
        }
        BCryptDestroyHash(hHash);
    }
    BCryptCloseAlgorithmProvider(hAlg, 0);
    return ok;
}

static bool Sha256File(const std::wstring& path, std::string& hexOut)
{
    HANDLE h = CreateFileW(LPth(path).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    BCRYPT_ALG_HANDLE hAlg = nullptr;
    if (BCryptOpenAlgorithmProvider(&hAlg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) { CloseHandle(h); return false; }
    DWORD objLen = 0, cb = 0, hashLen = 0;
    BCryptGetProperty(hAlg, BCRYPT_OBJECT_LENGTH, (PUCHAR)&objLen, sizeof(objLen), &cb, 0);
    BCryptGetProperty(hAlg, BCRYPT_HASH_LENGTH, (PUCHAR)&hashLen, sizeof(hashLen), &cb, 0);
    std::vector<UCHAR> obj(objLen), hash(hashLen);
    BCRYPT_HASH_HANDLE hHash = nullptr;
    bool ok = false;
    if (BCryptCreateHash(hAlg, &hHash, obj.data(), objLen, nullptr, 0, 0) == 0)
    {
        std::vector<UCHAR> buf(1 << 20);
        bool readOk = true;
        for (;;)
        {
            DWORD rd = 0;
            if (!ReadFile(h, buf.data(), (DWORD)buf.size(), &rd, nullptr)) { readOk = false; break; }
            if (rd == 0) break;
            if (BCryptHashData(hHash, buf.data(), rd, 0) != 0) { readOk = false; break; }
        }
        if (readOk && BCryptFinishHash(hHash, hash.data(), hashLen, 0) == 0)
        {
            static const char* hx = "0123456789abcdef";
            hexOut.clear();
            for (DWORD i = 0; i < hashLen; i++) { hexOut += hx[hash[i] >> 4]; hexOut += hx[hash[i] & 15]; }
            ok = true;
        }
        BCryptDestroyHash(hHash);
    }
    BCryptCloseAlgorithmProvider(hAlg, 0);
    CloseHandle(h);
    return ok;
}

// ------------------------------------------------------------------ манифест и локальное состояние
struct Ent { std::wstring path, url, curl; long long size = 0, csize = 0, usize = 0; std::string sha; };
struct RemoteManifest
{
    bool valid = false;
    std::wstring version, notes, rawBase, paksVersion, launcherVersion, launcherUrl;
    std::string launcherSha;
    long long launcherSize = 0;
    std::vector<Ent> core, paks, paksZ;
};
struct LocalState
{
    bool valid = false;
    std::wstring version, paksVersion;
    std::vector<Ent> core, paks;
};

static std::vector<std::wstring> SplitChar(const std::wstring& s, wchar_t sep)
{
    std::vector<std::wstring> out; size_t i = 0;
    while (i <= s.size())
    {
        size_t j = s.find(sep, i);
        if (j == std::wstring::npos) j = s.size();
        out.push_back(s.substr(i, j - i));
        i = j + 1;
        if (j == s.size()) break;
    }
    return out;
}

static std::wstring NormKey(std::wstring q) { for (auto& c : q) if (c == L'\\') c = L'/'; return Lower(q); }

static RemoteManifest ParseRemoteManifest(const std::string& text)
{
    RemoteManifest m;
    std::wstring t = Utf8ToWide(text);
    if (!t.empty() && t[0] == 0xFEFF) t.erase(0, 1);
    size_t i = 0; bool header = false;
    while (i < t.size())
    {
        size_t j = t.find(L'\n', i); if (j == std::wstring::npos) j = t.size();
        std::wstring line = t.substr(i, j - i);
        if (!line.empty() && line.back() == L'\r') line.pop_back();
        i = j + 1;
        if (line == L"PWE-MANIFEST 1") { header = true; continue; }
        size_t eq = line.find(L'=');
        if (eq == std::wstring::npos) continue;
        std::wstring k = line.substr(0, eq), v = line.substr(eq + 1);
        if (k == L"version") m.version = v;
        else if (k == L"notes") m.notes = v;
        else if (k == L"raw_base") m.rawBase = v;
        else if (k == L"paks_version") m.paksVersion = v;
        else if (k == L"launcher_version") m.launcherVersion = v;
        else if (k == L"launcher_url") m.launcherUrl = v;
        else if (k == L"launcher_sha256") m.launcherSha = WideToUtf8(v);
        else if (k == L"launcher_size") m.launcherSize = _wtoi64(v.c_str());
        else if (k == L"core" || k == L"pak" || k == L"cz")
        {
            auto p = SplitChar(v, L'|');
            if (k == L"core" && p.size() >= 3) { Ent e; e.sha = WideToUtf8(p[0]); e.size = _wtoi64(p[1].c_str()); e.path = p[2]; m.core.push_back(e); }
            if (k == L"pak" && p.size() >= 4) { Ent e; e.sha = WideToUtf8(p[0]); e.size = _wtoi64(p[1].c_str()); e.path = p[2]; e.url = p[3]; m.paks.push_back(e); }
            if (k == L"cz" && p.size() >= 5) { Ent e; e.sha = WideToUtf8(p[0]); e.usize = _wtoi64(p[1].c_str()); e.csize = _wtoi64(p[2].c_str()); e.path = p[3]; e.url = p[4]; m.paksZ.push_back(e); }
        }
    }
    for (auto& e : m.paks)
    {
        std::wstring key = NormKey(e.path);
        for (auto& z : m.paksZ)
            if (z.csize > 0 && z.usize > 0 && !z.url.empty() && NormKey(z.path) == key) { e.curl = z.url; e.csize = z.csize; e.usize = z.usize; break; }
    }
    m.valid = header && !m.version.empty() && !m.rawBase.empty() && !m.core.empty();
    return m;
}

static std::wstring StatePath(const std::wstring& gameDir) { return JoinPath(gameDir, L"_PWE_ClientPack_state.txt"); }

static LocalState LoadState(const std::wstring& gameDir)
{
    LocalState s;
    std::string raw; if (!ReadAllBytes(StatePath(gameDir), raw)) return s;
    std::wstring t = Utf8ToWide(raw);
    if (!t.empty() && t[0] == 0xFEFF) t.erase(0, 1);
    size_t i = 0; bool header = false;
    while (i < t.size())
    {
        size_t j = t.find(L'\n', i); if (j == std::wstring::npos) j = t.size();
        std::wstring line = t.substr(i, j - i);
        if (!line.empty() && line.back() == L'\r') line.pop_back();
        i = j + 1;
        if (line == L"PWE-STATE 1") { header = true; continue; }
        size_t eq = line.find(L'=');
        if (eq == std::wstring::npos) continue;
        std::wstring k = line.substr(0, eq), v = line.substr(eq + 1);
        if (k == L"version") s.version = v;
        else if (k == L"paks_version") s.paksVersion = v;
        else if (k == L"core" || k == L"pak")
        {
            auto p = SplitChar(v, L'|');
            if (p.size() >= 3)
            {
                Ent e; e.sha = WideToUtf8(p[0]); e.size = _wtoi64(p[1].c_str()); e.path = p[2];
                if (k == L"core") s.core.push_back(e); else s.paks.push_back(e);
            }
        }
    }
    s.valid = header;
    return s;
}

static bool SaveState(const std::wstring& gameDir, const LocalState& s)
{
    std::string out = "PWE-STATE 1\r\nversion=" + WideToUtf8(s.version) + "\r\npaks_version=" + WideToUtf8(s.paksVersion) + "\r\n";
    for (auto& e : s.core) out += "core=" + e.sha + "|" + std::to_string(e.size) + "|" + WideToUtf8(e.path) + "\r\n";
    for (auto& e : s.paks) out += "pak=" + e.sha + "|" + std::to_string(e.size) + "|" + WideToUtf8(e.path) + "\r\n";
    return WriteAllBytes(StatePath(gameDir), out);
}

struct UpdatePlan
{
    std::vector<Ent> coreDl, pakDl;
    std::vector<std::wstring> removePaths;
    bool launcherNew = false;
    long long bytes = 0;
    int filesToDownload = 0;
};

static UpdatePlan BuildPlan(const RemoteManifest& man, const LocalState& st, const std::wstring& gameDir)
{
    UpdatePlan p;
    auto KeyOf = [](std::wstring q) { return NormKey(q); };
    std::map<std::wstring, Ent> stCore, stPak, manCore;
    for (auto& e : st.core) stCore[KeyOf(e.path)] = e;
    for (auto& e : st.paks) stPak[KeyOf(e.path)] = e;
    for (auto& e : man.core) manCore[KeyOf(e.path)] = e;
    for (auto& e : man.core)
    {
        std::wstring low = KeyOf(e.path);
        auto it = stCore.find(low);
        if (it != stCore.end() && !it->second.sha.empty() && it->second.sha == e.sha) continue;
        if (it == stCore.end() || it->second.sha.empty())
        {
            // локальный файл без известного хэша: считаем sha256 и сверяем
            std::wstring full = JoinPath(gameDir, e.path);
            if (FileExistsL(full) && FileSizeL(full) == e.size)
            {
                std::string h;
                if (Sha256File(full, h) && h == e.sha) continue;
            }
        }
        p.coreDl.push_back(e);
    }
    for (auto& e : st.core) if (!manCore.count(KeyOf(e.path))) p.removePaths.push_back(e.path);

    bool paksSame = st.valid && !st.paksVersion.empty() && st.paksVersion == man.paksVersion && st.paks.size() == man.paks.size();
    if (!paksSame)
    {
        for (auto& e : man.paks)
        {
            auto it = stPak.find(KeyOf(e.path));
            if (it != stPak.end() && !e.sha.empty() && it->second.sha == e.sha) continue;
            std::wstring full = JoinPath(gameDir, e.path);
            if (FileExistsL(full) && FileSizeL(full) == e.size)
            {
                // файл уже на месте (поставлен локально/старым установщиком): доверяем размеру
                continue;
            }
            p.pakDl.push_back(e);
        }
    }
    if (!man.launcherVersion.empty() && CmpVer(man.launcherVersion, kAppVersion) > 0 && !man.launcherUrl.empty()) p.launcherNew = true;
    for (auto& e : p.coreDl) p.bytes += e.size;
    for (auto& e : p.pakDl) p.bytes += (!e.curl.empty() && e.csize > 0) ? e.csize : e.size;
    if (p.launcherNew) p.bytes += man.launcherSize;
    p.filesToDownload = (int)(p.coreDl.size() + p.pakDl.size());
    return p;
}

static bool DownloadToFile(const std::wstring& url, const std::wstring& dst, const std::wstring& what, Reporter& rep, long long baseBytes, long long totalBytes, std::wstring& err, const std::function<void(long long, long long)>& onProg = nullptr)
{
    DirCreate(ParentDir(dst));
    DeleteFileW(LPth(dst).c_str());
    HANDLE h = CreateFileW(LPth(dst).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) { err = L"не удалось создать файл на диске"; return false; }
    ULONGLONG lastTick = 0;
    auto prog = [&](long long got, long long total)
    {
        ULONGLONG now = GetTickCount64();
        if (now - lastTick < 90 && got != total) return;
        lastTick = now;
        if (onProg) onProg(got, total > 0 ? total : 0);
        else if (totalBytes > 0) rep.progress((int)((baseBytes + got) / 1024), (int)(totalBytes / 1024));
        wchar_t b[400];
        swprintf_s(b, L"Скачиваю: %s  (%s / %s)", what.c_str(), FmtSize(got).c_str(), FmtSize(total > 0 ? total : 0).c_str());
        rep.status(b);
    };
    bool ok = HttpGetTo(url, err, [&](const char* d, size_t n) { DWORD wr = 0; return WriteFile(h, d, (DWORD)n, &wr, nullptr) && wr == n; }, nullptr, prog, 60000);
    CloseHandle(h);
    if (!ok) DeleteFileW(LPth(dst).c_str());
    return ok;
}

static bool ReadFileBytesBig(const std::wstring& p, std::string& out, long long maxBytes)
{
    out.clear();
    HANDLE h = CreateFileW(LPth(p).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz{};
    if (!GetFileSizeEx(h, &sz) || sz.QuadPart <= 0 || sz.QuadPart > maxBytes) { CloseHandle(h); return false; }
    out.resize((size_t)sz.QuadPart);
    size_t off = 0; bool ok = true;
    while (off < out.size())
    {
        DWORD rd = 0;
        DWORD chunk = (DWORD)std::min<size_t>(out.size() - off, 1u << 24);
        if (!ReadFile(h, &out[off], chunk, &rd, nullptr) || rd == 0) { ok = false; break; }
        off += rd;
    }
    CloseHandle(h);
    if (!ok) out.clear();
    return ok;
}

// распаковка zlib-потока (сжатый пак .zz) в файл dst; usize - ожидаемый размер распакованного пака
static bool InflateToFile(const std::wstring& srcZz, const std::wstring& dst, long long usize, std::wstring& err)
{
    std::string zin;
    if (!ReadFileBytesBig(srcZz, zin, 768LL << 20)) { err = L"не удалось прочитать сжатый файл"; return false; }
    if (usize <= 0 || usize > (2LL << 30)) { err = L"неверный размер распакованного файла"; return false; }
    std::vector<unsigned char> out((size_t)usize);
    mz_ulong dlen = (mz_ulong)usize;
    int rc = mz_uncompress(out.data(), &dlen, (const unsigned char*)zin.data(), (mz_ulong)zin.size());
    if (rc != MZ_OK || dlen != (mz_ulong)usize) { err = L"ошибка распаковки (" + std::to_wstring(rc) + L")"; return false; }
    HANDLE h = CreateFileW(LPth(dst).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) { err = L"не удалось создать файл на диске"; return false; }
    bool ok = true; size_t off = 0;
    while (off < out.size())
    {
        DWORD wr = 0;
        DWORD chunk = (DWORD)std::min<size_t>(out.size() - off, 1u << 24);
        if (!WriteFile(h, out.data() + off, chunk, &wr, nullptr) || wr != chunk) { ok = false; break; }
        off += wr;
    }
    CloseHandle(h);
    if (!ok) { DeleteFileW(LPth(dst).c_str()); err = L"ошибка записи на диск"; }
    return ok;
}

static WorkerResult DoUpdate(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep, bool installMode = false)
{
    WorkerResult r;
    (void)root;
    std::wstring gameDir = CleanPath(gameDirIn);
    Log(std::wstring(installMode ? L"Запуск установки из интернета (" : L"Запуск обновления с GitHub (") + g_repoBase + L"). Установщик: " + ExePath());
    Log(L"Лог: " + g_logPath);
    if (IsGameRunning())
    {
        r.title = L"Palworld запущен";
        r.msg = std::wstring(L"Игра сейчас запущена. Закрой Palworld и нажми ") + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.";
        Log(L"ОШИБКА: Palworld-Win64-Shipping.exe запущен");
        return r;
    }
    if (!LooksLikeGameDir(gameDir))
    {
        r.title = L"Папка игры не найдена";
        r.msg = L"В выбранной папке нет Palworld. Укажи папку игры кнопкой «Обзор…».";
        Log(L"ОШИБКА: неверная папка игры: " + gameDir);
        return r;
    }
    if (!GameDirWritable(gameDir))
    {
        r.title = L"Нет прав на запись";
        r.msg = L"Нет прав на запись в папку игры. Запусти установщик от имени администратора и повтори ещё раз.";
        Log(L"ОШИБКА: папка игры не доступна для записи");
        return r;
    }
    Log(L"Папка игры: " + gameDir);
    rep.status(installMode ? L"Скачиваю список файлов с GitHub…" : L"Проверяю обновления на GitHub…");
    rep.progress(0, 0);
    std::string mtext; std::wstring err;
    if (!HttpGetString(g_repoBase + L"manifest.txt", mtext, err))
    {
        r.title = L"GitHub недоступен";
        r.msg = L"Не удалось получить manifest.txt с GitHub:\n" + err + (installMode ? L"\n\nПроверь интернет и повтори позже." : L"\n\nПроверь интернет и повтори позже — текущая версия модпака продолжает работать.");
        Log(L"ОШИБКА: manifest.txt: " + err);
        return r;
    }
    RemoteManifest man = ParseRemoteManifest(mtext);
    if (!man.valid)
    {
        r.title = L"Некорректный манифест";
        r.msg = L"manifest.txt с GitHub не распознан (файл повреждён или репозиторий ещё не настроен).";
        Log(L"ОШИБКА: manifest не распознан");
        return r;
    }
    Log(L"Манифест: версия " + man.version + L", ядро " + std::to_wstring(man.core.size()) + L", паков " + std::to_wstring(man.paks.size()) + L" (paks-v" + man.paksVersion + L")");
    LocalState st = LoadState(gameDir);
    UpdatePlan plan = BuildPlan(man, st, gameDir);
    long long totalBytes = plan.bytes;
    Log(L"План: скачать ядро " + std::to_wstring(plan.coreDl.size()) + L", паков " + std::to_wstring(plan.pakDl.size()) + L", удалить " + std::to_wstring(plan.removePaths.size()) + L", лаунчер " + (plan.launcherNew ? L"да" : L"нет") + L", объём " + FmtSize(totalBytes));
    if (plan.coreDl.empty() && plan.pakDl.empty() && plan.removePaths.empty() && !plan.launcherNew)
    {
        LocalState ns; ns.valid = true; ns.version = man.version; ns.paksVersion = man.paksVersion;
        ns.core = man.core; ns.paks = man.paks;
        SaveState(gameDir, ns);
        {
            // самолечение: список установленных файлов для «Удалить» мог потеряться (старые версии/ручное удаление)
            std::wstring instPath = JoinPath(gameDir, L"_PWE_ClientPack_installed.txt");
            std::set<std::wstring> inst;
            for (auto& e : man.core) inst.insert(e.path);
            for (auto& e : man.paks) inst.insert(e.path);
            if (!FileExistsL(instPath)) Log(L"Список установленных файлов отсутствовал — восстановлен (" + std::to_wstring(inst.size()) + L" файлов)");
            SaveManifest(instPath, inst);
        }
        rep.status(L"Готово!"); rep.progress(1, 1);
        r.ok = true; r.title = installMode ? L"Уже установлено" : L"Обновлений нет"; r.msg = L"Установлена последняя версия — v" + man.version + L".";
        Log(installMode ? L"Установка не требуется: уже установлена последняя версия." : L"Обновление не требуется: установлена последняя версия.");
        return r;
    }
    long long doneBytes = 0;
    int dlFiles = 0;
    const int totalFiles = (int)(plan.coreDl.size() + plan.pakDl.size());
    // Слоты прогресса: по одному на поток загрузки ядра (слот 0 — последовательные паки).
    struct DlSlot { std::atomic<long long> got{ 0 }, total{ 0 }; };
    const int kDlSlots = 8;
    std::vector<DlSlot> slots(kDlSlots);
    std::mutex dlMx;                 // защищает doneBytes, dlFiles и r между потоками
    // Общий прогресс: половина веса — файлы, половина — байты. Полоса двигается ровно и на тысяче мелких файлов ядра, и на больших паках.
    auto reportWork = [&]()
    {
        long long db; int df;
        { std::lock_guard<std::mutex> lk(dlMx); db = doneBytes; df = dlFiles; }
        long long inflightBytes = 0;
        double inflightFrac = 0.0;
        for (auto& s : slots)
        {
            long long g = s.got.load(), t = s.total.load();
            inflightBytes += g;
            if (t > 0) inflightFrac += (double)g / (double)t;
        }
        double fFiles = (totalFiles > 0) ? ((double)df + inflightFrac) / (double)totalFiles : 0.0;
        double fBytes = (totalBytes > 0) ? (double)(db + inflightBytes) / (double)totalBytes : 0.0;
        if (fFiles > 1.0) fFiles = 1.0;
        if (fBytes > 1.0) fBytes = 1.0;
        double f = 0.5 * fFiles + 0.5 * fBytes;
        if (f < 0.0) f = 0.0;
        if (f > 1.0) f = 1.0;
        rep.progress((int)(f * 1000.0), 1000);
        if (rep.info)
        {
            wchar_t ib[256];
            swprintf_s(ib, L"%d из %d  ·  %s из %s  ·  %d%%", df, totalFiles, FmtSize(db + inflightBytes).c_str(), FmtSize(totalBytes).c_str(), (int)(f * 100.0 + 0.5));
            rep.info(ib);
        }
    };
    reportWork();
    auto applyOne = [&](const Ent& e, const std::wstring& url, const wchar_t* kind, int slot = 0, Reporter* repOpt = nullptr) -> bool
    {
        std::wstring dst = JoinPath(gameDir, e.path);
        std::wstring tmp = dst + L".pwe_tmp";
        std::wstring what = e.path.substr(e.path.find_last_of(L"\\/") + 1);
        std::wstring werr;
        Reporter& rp = repOpt ? *repOpt : rep;
        auto onProg = [&](long long got, long long total)
        {
            slots[slot].got = got;
            slots[slot].total = total > 0 ? total : 0;
            reportWork();
        };
        auto fail = [&](const wchar_t* title, const std::wstring& msg, const std::wstring& logMsg) -> bool
        {
            slots[slot].got = 0; slots[slot].total = 0;
            {
                std::lock_guard<std::mutex> lk(dlMx);
                if (r.title.empty()) { r.title = title; r.msg = msg; }
            }
            Log(logMsg);
            return false;
        };
        if (!DownloadToFile(url, tmp, what, rp, 0, 0, werr, onProg))
            return fail(L"Ошибка загрузки",
                L"Не удалось скачать:\n" + e.path + L"\n(" + werr + L")\n\nПроверь интернет и нажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.",
                L"ОШИБКА загрузки: " + e.path + L": " + werr);
        std::string h;
        if (!Sha256File(tmp, h) || h != e.sha)
        {
            DeleteFileW(LPth(tmp).c_str());
            return fail(L"Файл повреждён",
                L"Контрольная сумма не совпала после скачивания:\n" + e.path + L"\n\nНажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз (возможно, сеть обрывает загрузку).",
                L"ОШИБКА sha256: " + e.path);
        }
        DirCreate(ParentDir(dst));
        if (!MoveFileExW(LPth(tmp).c_str(), LPth(dst).c_str(), MOVEFILE_REPLACE_EXISTING))
        {
            DeleteFileW(LPth(tmp).c_str());
            return fail(L"Не удалось записать файл",
                L"Не удалось заменить файл:\n" + e.path + L"\n\nЗакрой игру и повтори (возможно, файл занят антивирусом).",
                L"ОШИБКА MoveFile: " + e.path);
        }
        {
            std::lock_guard<std::mutex> lk(dlMx);
            doneBytes += e.size;
            dlFiles++;
        }
        slots[slot].got = 0; slots[slot].total = 0;
        reportWork();
        Log((std::wstring(kind) + L": " + e.path));
        return true;
    };
    // сжатый пак: скачать .zz с GitHub Release, распаковать (zlib/miniz), проверить sha256 распакованного
    auto applyPacked = [&](const Ent& e, const wchar_t* kind) -> bool
    {
        std::wstring dst = JoinPath(gameDir, e.path);
        std::wstring tmp = dst + L".pwe_tmp";
        std::wstring zz = tmp + L".zz";
        std::wstring what = e.path.substr(e.path.find_last_of(L"\\/") + 1);
        std::wstring werr;
        if (!DownloadToFile(e.curl, zz, what, rep, 0, 0, werr, [&](long long got, long long total) { slots[0].got = got; slots[0].total = total > 0 ? total : 0; reportWork(); }))
        {
            r.title = L"Ошибка загрузки";
            r.msg = L"Не удалось скачать:\n" + e.path + L"\n(" + werr + L")\n\nПроверь интернет и нажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.";
            Log(L"ОШИБКА загрузки: " + e.path + L": " + werr);
            return false;
        }
        doneBytes += e.csize;
        slots[0].got = 0; slots[0].total = 0;
        reportWork();
        rep.status(L"Распаковываю: " + what);
        std::wstring ierr;
        if (!InflateToFile(zz, tmp, e.usize, ierr))
        {
            DeleteFileW(LPth(zz).c_str());
            r.title = L"Ошибка распаковки";
            r.msg = L"Не удалось распаковать файл:\n" + e.path + L"\n(" + ierr + L")\n\nНажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.";
            Log(L"ОШИБКА распаковки: " + e.path + L": " + ierr);
            return false;
        }
        DeleteFileW(LPth(zz).c_str());
        std::string h;
        if (!Sha256File(tmp, h) || h != e.sha)
        {
            DeleteFileW(LPth(tmp).c_str());
            r.title = L"Файл повреждён";
            r.msg = L"Контрольная сумма не совпала после распаковки:\n" + e.path + L"\n\nНажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз (возможно, сеть обрывает загрузку).";
            Log(L"ОШИБКА sha256: " + e.path);
            return false;
        }
        DirCreate(ParentDir(dst));
        if (!MoveFileExW(LPth(tmp).c_str(), LPth(dst).c_str(), MOVEFILE_REPLACE_EXISTING))
        {
            DeleteFileW(LPth(tmp).c_str());
            r.title = L"Не удалось записать файл";
            r.msg = L"Не удалось заменить файл:\n" + e.path + L"\n\nЗакрой игру и повтори (возможно, файл занят антивирусом).";
            Log(L"ОШИБКА MoveFile: " + e.path);
            return false;
        }
        dlFiles++;
        slots[0].got = 0; slots[0].total = 0;
        reportWork();
        Log((std::wstring(kind) + L": " + e.path));
        return true;
    };
    // 1) файлы ядра: пул потоков. Мелких файлов больше тысячи, и последовательно они упираются в задержку каждого запроса.
    if (!plan.coreDl.empty())
    {
        std::wstring rawBase = man.rawBase;
        if (!rawBase.empty() && rawBase.back() != L'/') rawBase += L'/';
        int nThreads = (std::min)(kDlSlots, (int)plan.coreDl.size());
        if (nThreads < 1) nThreads = 1;
        std::atomic<size_t> nextIdx{ 0 };
        std::atomic<bool> failed{ false };
        std::atomic<long long> lastStatusTick{ 0 };
        std::vector<std::thread> pool;
        pool.reserve((size_t)nThreads);
        for (int t = 0; t < nThreads; ++t)
        {
            pool.emplace_back([&, t]()
            {
                // общий статус обновляем не чаще раза в 150 мс, чтобы строка не мигала именами файлов
                Reporter wrep;
                wrep.status = [&](const std::wstring& s)
                {
                    long long now = (long long)GetTickCount64();
                    long long prev = lastStatusTick.load();
                    if (now - prev < 150) return;
                    if (!lastStatusTick.compare_exchange_strong(prev, now)) return;
                    rep.status(s);
                };
                wrep.progress = [](int, int) {};
                wrep.info = [](const std::wstring&) {};
                for (;;)
                {
                    if (failed.load()) break;
                    size_t i = nextIdx.fetch_add(1);
                    if (i >= plan.coreDl.size()) break;
                    const Ent& e = plan.coreDl[i];
                    std::wstring url = rawBase + L"client/" + UrlEncodePath(e.path);
                    if (!applyOne(e, url, installMode ? L"Установлен файл ядра" : L"Обновлён файл ядра", t, &wrep))
                    {
                        failed.store(true);
                        break;
                    }
                }
            });
        }
        for (auto& th : pool) th.join();
        if (failed.load()) return r;
    }
    // 2) паки (только изменённые): сжатые с GitHub Release (cz=) или обычные
    for (auto& e : plan.pakDl)
    {
        if (!e.curl.empty() && e.csize > 0 && e.usize > 0)
        {
            if (!applyPacked(e, installMode ? L"Установлен пак" : L"Обновлён пак")) return r;
        }
        else if (!applyOne(e, e.url, installMode ? L"Установлен пак" : L"Обновлён пак")) return r;
    }
    rep.progress(1000, 1000);
    if (rep.info) rep.info(L"");
    // 3) устаревшие файлы
    for (auto& rel : plan.removePaths)
    {
        std::wstring full = JoinPath(gameDir, rel);
        if (FileExistsL(full) && DeleteFileW(LPth(full).c_str())) Log(L"Удалён устаревший файл: " + rel);
    }
    // 4) состояние + список файлов для «Удалить»
    LocalState ns; ns.valid = true; ns.version = man.version; ns.paksVersion = man.paksVersion;
    ns.core = man.core; ns.paks = man.paks;
    SaveState(gameDir, ns);
    {
        std::set<std::wstring> inst;
        for (auto& e : man.core) inst.insert(e.path);
        for (auto& e : man.paks) inst.insert(e.path);
        SaveManifest(JoinPath(gameDir, L"_PWE_ClientPack_installed.txt"), inst);
    }
    // 5) самообновление лаунчера
    bool launcherDone = false;
    if (plan.launcherNew)
    {
        if (RunningFromTemp()) Log(L"Лаунчер: пропускаю самообновление (запущен из временной папки)");
        else
        {
            std::wstring newExe = JoinPath(g_exeDir, L"PWE_Setup.exe.new");
            rep.status(L"Скачиваю новую версию лаунчера…");
            std::wstring werr;
            if (DownloadToFile(man.launcherUrl, newExe, L"PWE_Setup.exe", rep, doneBytes, totalBytes, werr, [](long long, long long) {}))
            {
                std::string h;
                if (Sha256File(newExe, h) && h == man.launcherSha)
                {
                    g_pendingLauncherUpdate = true;
                    launcherDone = true;
                    Log(L"Лаунчер скачан (" + FmtSize(man.launcherSize) + L") — подменится при выходе.");
                }
                else { DeleteFileW(LPth(newExe).c_str()); Log(L"Лаунчер: sha256 не совпал, пропускаю"); }
            }
            else Log(L"Лаунчер: не скачался: " + werr);
        }
    }
    rep.status(L"Готово!");
    rep.progress(1, 1);
    if (installMode)
    {
        Log(L"Установка из интернета завершена: версия " + man.version + L", скачано файлов " + std::to_wstring(dlFiles) + L", удалено " + std::to_wstring(plan.removePaths.size()) + L".");
        std::vector<std::wstring> bad;
        for (auto& k : kKeyFiles)
        {
            std::wstring p = JoinPath(gameDir, k.rel);
            if (!FileExistsL(p)) { bad.push_back(std::wstring(k.rel) + L" (нет файла)"); continue; }
            long long sz = FileSizeL(p);
            if (k.size > 0 && sz != k.size) bad.push_back(std::wstring(k.rel) + L" (размер " + std::to_wstring(sz) + L", ожидался " + std::to_wstring(k.size) + L")");
        }
        if (!bad.empty())
        {
            std::wstring list;
            for (auto& b : bad) { list += L"\n  " + b; Log(L"Проверка не пройдена: " + b); }
            r.title = L"Ключевые файлы отсутствуют или повреждены";
            r.msg = L"Файлы скачаны, но проверка не прошла:" + list + L"\n\nСкорее всего файлы удаляет антивирус. Добавь папку игры в исключения Защитника Windows / антивируса и запусти установку снова.";
            return r;
        }
        Log(L"Проверка ключевых файлов: OK");
        r.ok = true;
        r.title = L"Готово! Модпак установлен";
        r.msg = L"Версия v" + man.version + L" · файлов: " + std::to_wstring(dlFiles) + L" · " + FmtSize(plan.bytes) + L".";
        return r;
    }
    Log(L"Обновление завершено: версия " + man.version + L", скачано файлов " + std::to_wstring(dlFiles) + L", удалено " + std::to_wstring(plan.removePaths.size()) + L".");
    r.ok = true;
    r.title = L"Обновлено до v" + man.version;
    r.msg = L"Файлов: " + std::to_wstring(dlFiles) + L" · " + FmtSize(plan.bytes) + L".";
    (void)launcherDone;
    return r;
}

static WorkerResult DoOnlineInstall(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep)
{
    return DoUpdate(root, gameDirIn, rep, true);
}

struct UpdateCheck
{
    bool done = false, available = false, error = false, launcherNew = false, needGameDir = false;
    std::wstring err, version, notes;
    int files = 0;
    long long bytes = 0;
};
static UpdateCheck g_upd;
static std::atomic<bool> g_checking{ false };
static std::thread g_checkThread;

static UpdateCheck DoCheck(const std::wstring& gameDirIn)
{
    UpdateCheck u;
    std::string mtext; std::wstring err;
    if (!HttpGetString(g_repoBase + L"manifest.txt", mtext, err, 12000)) { u.error = true; u.err = err; return u; }
    RemoteManifest man = ParseRemoteManifest(mtext);
    if (!man.valid) { u.error = true; u.err = L"некорректный manifest.txt"; return u; }
    u.version = man.version; u.notes = man.notes;
    std::wstring gameDir = CleanPath(gameDirIn);
    if (gameDir.empty() || !LooksLikeGameDir(gameDir)) { u.error = true; u.needGameDir = true; u.err = L"сначала укажи папку игры"; return u; }
    LocalState st = LoadState(gameDir);
    UpdatePlan plan = BuildPlan(man, st, gameDir);
    u.launcherNew = plan.launcherNew;
    u.files = plan.filesToDownload;
    u.bytes = plan.bytes;
    u.available = !(plan.coreDl.empty() && plan.pakDl.empty() && plan.removePaths.empty() && !plan.launcherNew);
    return u;
}

static WorkerResult DoInstall(const std::wstring& root, const std::wstring& payload, const std::wstring& gameDirIn, Reporter& rep)
{
    WorkerResult r;
    std::wstring gameDir = CleanPath(gameDirIn);
    Log(L"Запуск установки. Установщик: " + ExePath());
    Log(L"Лог: " + g_logPath);

    if (RunningFromTemp())
    {
        r.title = L"Установщик запущен из временной папки";
        r.msg = L"Похоже, PWE_Setup.exe нажат прямо внутри архива — Windows распаковывает во временную папку только сам exe, рядом нет папки payload.\n\nРаспакуй ВЕСЬ архив в обычную папку (правый клик по zip → «Извлечь все…» или 7-Zip), например C:\\PWE_ClientPack, и запусти PWE_Setup.exe оттуда.";
        Log(L"ОШИБКА: запуск из временной папки: " + g_exeDir);
        return r;
    }
    if (!DirExistsL(payload))
    {
        r.title = L"Не найдена папка payload";
        r.msg = L"Рядом с PWE_Setup.exe нет папки payload — архив распакован не полностью.\n\nРаспакуй ВЕСЬ архив в обычную папку и запусти PWE_Setup.exe оттуда.";
        Log(L"ОШИБКА: нет папки payload: " + payload);
        return r;
    }
    if (IsGameRunning())
    {
        r.title = L"Palworld запущен";
        r.msg = L"Игра сейчас запущена. Закрой Palworld и нажми «Установить» ещё раз.";
        Log(L"ОШИБКА: Palworld-Win64-Shipping.exe запущен");
        return r;
    }
    if (!LooksLikeGameDir(gameDir))
    {
        r.title = L"Папка игры не найдена";
        r.msg = L"В выбранной папке нет Pal\\Binaries\\Win64\\Palworld-Win64-Shipping.exe.\n\nУкажи папку игры (например D:\\SteamLibrary\\steamapps\\common\\Palworld) кнопкой «Обзор…».";
        Log(L"ОШИБКА: неверная папка игры: " + gameDir);
        return r;
    }
    Log(L"Папка игры: " + gameDir);
    {
        long long exeSize = FileSizeL(JoinPath(gameDir, L"Pal\\Binaries\\Win64\\Palworld-Win64-Shipping.exe"));
        Log(L"Palworld-Win64-Shipping.exe: " + std::to_wstring(exeSize) + L" байт");
        if (exeSize != 158141000)
        {
            Log(L"ВНИМАНИЕ: размер exe не совпадает с ожидаемым (158141000 = build 6044). Если игра обновлялась в Steam - моды могут не заработать.");
        }
    }
    if (!GameDirWritable(gameDir))
    {
        r.title = L"Нет прав на запись";
        r.msg = L"Нет прав на запись в папку игры. Запусти установщик от имени администратора (правый клик по PWE_Setup.exe → «Запуск от имени администратора»).";
        Log(L"ОШИБКА: папка игры не доступна для записи");
        return r;
    }

    rep.status(L"Считаю файлы модпака…");
    rep.progress(0, 0);
    std::vector<std::pair<std::wstring, std::wstring>> files;
    EnumFilesRec(payload, L"", files);
    Log(L"Файлов в payload: " + std::to_wstring(files.size()));
    if (files.size() < 100)
    {
        r.title = L"Архив распакован не полностью";
        r.msg = L"В папке payload всего " + std::to_wstring(files.size()) + L" файлов (ожидается больше сотни).\n\nРаспакуй архив заново (полностью) в обычную папку и повтори установку.";
        Log(L"ОШИБКА: файлов в payload мало");
        return r;
    }

    std::wstring stamp = NowStamp(true);
    std::wstring backupRoot = JoinPath(gameDir, L"_PWE_ClientPack_Backup_" + stamp);
    std::wstring manifestPath = JoinPath(gameDir, L"_PWE_ClientPack_installed.txt");
    std::set<std::wstring> manifest = LoadManifest(manifestPath);

    auto backupFile = [&](const std::wstring& rel)
    {
        std::wstring src = JoinPath(gameDir, rel);
        if (FileExistsL(src))
        {
            std::wstring dst = JoinPath(backupRoot, rel);
            DirCreate(ParentDir(dst));
            CopyLong(src, dst);
        }
    };

    int total = (int)files.size();
    int copied = 0, backed = 0, lastPct = -1;
    for (int i = 0; i < total; i++)
    {
        const std::wstring& src = files[i].first;
        const std::wstring& rel = files[i].second;
        std::wstring dst = JoinPath(gameDir, rel);
        try
        {
            if (!DirCreate(ParentDir(dst))) throw std::runtime_error("не удалось создать папку");
            if (FileExistsL(dst) && !manifest.count(rel)) { backupFile(rel); backed++; }   // свои же файлы с прошлой установки не бэкапим
            if (!CopyLong(src, dst)) throw std::runtime_error("ошибка копирования");
        }
        catch (const std::exception& e)
        {
            r.title = L"Ошибка копирования";
            r.msg = L"Не удалось скопировать файл:\n" + rel + L"\n(" + Utf8ToWide(e.what()) + L")\n\nЛог: " + g_logPath;
            Log(L"ОШИБКА копирования: " + rel + L" (" + Utf8ToWide(e.what()) + L")");
            return r;
        }
        manifest.insert(rel);
        copied++;
        int pct = (int)((long long)(i + 1) * 100 / total);
        if (pct != lastPct && (pct % 2 == 0 || i + 1 == total))
        {
            lastPct = pct;
            wchar_t b[128]; swprintf_s(b, L"Копирую файлы мода: %d из %d…", i + 1, total);
            rep.status(b);
            rep.progress(i + 1, total);
            if (rep.info) rep.info(L"файлов: " + std::to_wstring(i + 1) + L" из " + std::to_wstring(total));
        }
    }
    Log(L"Скопировано файлов: " + std::to_wstring(copied) + L", перезаписано с бэкапом: " + std::to_wstring(backed));

    // --- проверка ключевых файлов
    rep.status(L"Проверяю ключевые файлы…");
    rep.progress(0, 0);
    if (rep.info) rep.info(L"");
    std::vector<std::wstring> bad;
    for (auto& k : kKeyFiles)
    {
        std::wstring p = JoinPath(gameDir, k.rel);
        if (!FileExistsL(p)) { bad.push_back(std::wstring(k.rel) + L" (нет файла)"); continue; }
        long long sz = FileSizeL(p);
        if (k.size > 0 && sz != k.size) bad.push_back(std::wstring(k.rel) + L" (размер " + std::to_wstring(sz) + L", ожидался " + std::to_wstring(k.size) + L")");
    }
    if (!bad.empty())
    {
        std::wstring list;
        for (auto& b : bad) { list += L"\n  " + b; Log(L"Проверка не пройдена: " + b); }
        r.title = L"Ключевые файлы отсутствуют или повреждены";
        r.msg = L"После копирования проверка не прошла:" + list + L"\n\nСкорее всего файлы удаляет антивирус. Добавь папку игры в исключения Защитника Windows / антивируса и запусти установку снова.";
        return r;
    }
    Log(L"Проверка ключевых файлов: OK");

    // --- необязательный HUD Locator
    std::wstring optDir = JoinPath(root, L"Optional\\HUDLocator");
    if (DirExistsL(optDir))
    {
        std::vector<std::pair<std::wstring, std::wstring>> optFiles;
        EnumFilesRec(optDir, L"", optFiles);
        std::wstring modRel;
        for (auto& f : optFiles)
        {
            std::wstring low = Lower(f.second);
            if (EndsWithI(low, L"\\scripts\\main.lua")) { modRel = f.second.substr(0, f.second.size() - 16); break; }
        }
        if (!modRel.empty())
        {
            Log(L"Найден HUD Locator (" + modRel + L"), устанавливаю…");
            rep.status(L"Устанавливаю HUD Locator…");
            for (auto& f : optFiles)
            {
                std::wstring low = Lower(f.second);
                std::wstring pref = Lower(modRel) + L"\\";
                if (low.rfind(pref, 0) != 0) continue;
                std::wstring sub = f.second.substr(modRel.size() + 1);
                std::wstring rel = L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\HUDLocator\\" + sub;
                std::wstring dst = JoinPath(gameDir, rel);
                DirCreate(ParentDir(dst));
                if (FileExistsL(dst) && !manifest.count(rel)) backupFile(rel);
                CopyLong(f.first, dst);
                manifest.insert(rel);
            }
            std::wstring mt = JoinPath(gameDir, L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\mods.txt");
            if (FileExistsL(mt))
            {
                std::wstring txt = ReadAllTextUtf8(mt);
                std::wstring low = Lower(txt);
                if (low.find(L"hudlocator :") == std::wstring::npos && low.find(L"hudlocator:") == std::wstring::npos)
                {
                    std::vector<std::wstring> lines; size_t i = 0;
                    while (i <= txt.size())
                    {
                        size_t j = txt.find(L'\n', i); if (j == std::wstring::npos) j = txt.size();
                        std::wstring l = txt.substr(i, j - i); if (!l.empty() && l.back() == L'\r') l.pop_back();
                        lines.push_back(l); i = j + 1;
                        if (j == txt.size()) break;
                    }
                    std::vector<std::wstring> out; bool done = false;
                    for (auto& l : lines)
                    {
                        if (!done && !l.empty() && l[0] == L';') { out.push_back(L"HUDLocator : 1"); out.push_back(L""); done = true; }
                        out.push_back(l);
                    }
                    if (!done) out.push_back(L"HUDLocator : 1");
                    std::string a;
                    for (auto& l : out) a += WideToUtf8(l) + "\r\n";
                    WriteAllBytes(mt, a);
                    Log(L"HUD Locator прописан в mods.txt");
                }
            }
        }
    }

    if (!SaveManifest(manifestPath, manifest)) Log(L"ВНИМАНИЕ: не удалось записать манифест " + manifestPath);
    // локальное состояние для автообновления (хэши ядра; для паков достаточно размера)
    {
        rep.status(L"Считаю контрольные суммы…");
        LocalState st; st.valid = true; st.version = L""; st.paksVersion = L"";
        for (auto& rel : manifest)
        {
            std::wstring full = JoinPath(gameDir, rel);
            std::wstring low = Lower(rel);
            Ent e; e.path = rel; for (auto& c : e.path) if (c == L'\\') c = L'/'; e.size = FileSizeL(full); e.sha.clear();
            if (low.rfind(L"pal\\content\\paks\\~mods\\", 0) == 0) st.paks.push_back(e);
            else { Sha256File(full, e.sha); st.core.push_back(e); }
        }
        SaveState(gameDir, st);
        Log(L"Состояние для автообновления записано (ядро " + std::to_wstring(st.core.size()) + L", паков " + std::to_wstring(st.paks.size()) + L")");
    }
    rep.status(L"Готово!");
    rep.progress(1, 1);

    Log(L"Установка завершена успешно.");
    r.ok = true;
    r.title = L"Готово! Модпак установлен";
    r.msg = L"Скопировано файлов: " + std::to_wstring(copied) + L".";
    if (backed > 0) r.msg += L"\nБэкап перезаписанных файлов: " + backupRoot;
    return r;
}

static bool PruneEmptyDirs(const std::wstring& dir)
{
    std::vector<std::wstring> subs;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(LPth(JoinPath(dir, L"*")).c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return false;
    do { if (wcscmp(fd.cFileName, L".") && wcscmp(fd.cFileName, L"..") && (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) subs.push_back(fd.cFileName); } while (FindNextFileW(h, &fd));
    FindClose(h);
    for (auto& s : subs) PruneEmptyDirs(JoinPath(dir, s));
    bool empty = true;
    h = FindFirstFileW(LPth(JoinPath(dir, L"*")).c_str(), &fd);
    if (h != INVALID_HANDLE_VALUE)
    {
        do { if (wcscmp(fd.cFileName, L".") && wcscmp(fd.cFileName, L"..")) { empty = false; break; } } while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    if (empty) { RemoveDirectoryW(LPth(dir).c_str()); return true; }
    return false;
}

static WorkerResult DoUninstall(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep)
{
    WorkerResult r;
    (void)root;
    std::wstring gameDir = CleanPath(gameDirIn);
    Log(L"Запуск удаления. Установщик: " + ExePath());
    if (IsGameRunning())
    {
        r.title = L"Palworld запущен";
        r.msg = L"Игра сейчас запущена. Закрой Palworld и нажми «Удалить» ещё раз.";
        Log(L"ОШИБКА: Palworld-Win64-Shipping.exe запущен");
        return r;
    }
    if (!LooksLikeGameDir(gameDir))
    {
        r.title = L"Папка игры не найдена";
        r.msg = L"В выбранной папке нет Palworld. Укажи папку игры кнопкой «Обзор…».";
        return r;
    }
    std::wstring manifestPath = JoinPath(gameDir, L"_PWE_ClientPack_installed.txt");
    std::set<std::wstring> manifest;
    if (FileExistsL(manifestPath)) manifest = LoadManifest(manifestPath);
    if (manifest.empty())
    {
        // список мог потеряться (например, остался только _PWE_ClientPack_state.txt) — восстанавливаем из состояния
        LocalState st = LoadState(gameDir);
        if (st.valid)
        {
            auto addPath = [&](const std::wstring& rel)
            {
                if (rel.empty()) return;
                std::wstring q = rel; for (auto& c : q) if (c == L'/') c = L'\\';
                manifest.insert(q);
            };
            for (auto& e : st.core) addPath(e.path);
            for (auto& e : st.paks) addPath(e.path);
        }
        if (!manifest.empty())
            Log(L"Список установленных файлов не найден — восстановлен из состояния (" + std::to_wstring(manifest.size()) + L" файлов)");
    }
    if (manifest.empty())
    {
        r.title = L"Модпак не установлен";
        r.msg = L"Не найден список установленных файлов (_PWE_ClientPack_installed.txt) — похоже, модпак в эту папку не ставился через установщик.\n\nЕсли нужно снести все моды и мусор целиком — нажми «Очистить игру» (вернёт папку к ванильному состоянию).";
        Log(L"ОШИБКА: нет манифеста " + manifestPath);
        return r;
    }
    if (!GameDirWritable(gameDir))
    {
        r.title = L"Нет прав на запись";
        r.msg = L"Нет прав на запись в папку игры. Запусти установщик от имени администратора и повтори удаление.";
        return r;
    }
    int total = (int)manifest.size(), i = 0, removed = 0, lastPct = -1;
    for (auto& rel : manifest)
    {
        std::wstring p = JoinPath(gameDir, rel);
        if (FileExistsL(p) && DeleteFileW(LPth(p).c_str())) removed++;
        i++;
        int pct = (int)((long long)i * 100 / (total ? total : 1));
        if (pct != lastPct && pct % 5 == 0)
        {
            lastPct = pct;
            wchar_t b[128]; swprintf_s(b, L"Удаляю файлы мода: %d из %d…", i, total);
            rep.status(b);
            rep.progress(i, total);
            if (rep.info) rep.info(L"файлов: " + std::to_wstring(i) + L" из " + std::to_wstring(total));
        }
    }
    Log(L"Удалено файлов: " + std::to_wstring(removed) + L" из " + std::to_wstring(total));

    rep.status(L"Убираю пустые папки…");
    rep.progress(0, 0);
    if (rep.info) rep.info(L"");
    const wchar_t* bases[] = { L"Pal\\Binaries\\Win64\\ue4ss\\Mods", L"Pal\\Content\\Paks\\~mods" };
    for (auto* b : bases) { std::wstring d = JoinPath(gameDir, b); if (DirExistsL(d)) PruneEmptyDirs(d); }

    // восстановление из самого свежего бэкапа
    int restored = 0;
    std::wstring bestBk;
    {
        WIN32_FIND_DATAW fd;
        HANDLE h = FindFirstFileW(LPth(JoinPath(gameDir, L"_PWE_ClientPack_Backup_*")).c_str(), &fd);
        if (h != INVALID_HANDLE_VALUE)
        {
            do
            {
                if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))
                {
                    std::wstring nm = fd.cFileName;
                    if (nm > bestBk) bestBk = nm;
                }
            } while (FindNextFileW(h, &fd));
            FindClose(h);
        }
    }
    if (!bestBk.empty())
    {
        rep.status(L"Восстанавливаю файлы из бэкапа…");
        std::wstring bkDir = JoinPath(gameDir, bestBk);
        std::vector<std::pair<std::wstring, std::wstring>> bkFiles;
        EnumFilesRec(bkDir, L"", bkFiles);
        int k = 0;
        for (auto& f : bkFiles)
        {
            std::wstring dst = JoinPath(gameDir, f.second);
            DirCreate(ParentDir(dst));
            if (CopyLong(f.first, dst)) restored++;
            k++;
            if (k % 20 == 0) { rep.progress(k, (int)bkFiles.size()); if (rep.info) rep.info(L"файлов: " + std::to_wstring(k) + L" из " + std::to_wstring(bkFiles.size())); }
        }
        Log(L"Восстановлено из бэкапа " + bestBk + L": " + std::to_wstring(restored));
    }
    DeleteFileW(LPth(manifestPath).c_str());
    DeleteFileW(LPth(StatePath(gameDir)).c_str());
    rep.status(L"Готово!");
    rep.progress(1, 1);
    Log(L"Удаление завершено.");
    r.ok = true;
    r.title = L"Модпак удалён";
    r.msg = L"Удалено файлов: " + std::to_wstring(removed) + L".";
    if (restored > 0) r.msg += L"\nВосстановлено из бэкапа: " + std::to_wstring(restored) + L".";
    return r;
}

// ------------------------------------------------------------------ очистка папки игры до ванильного состояния
static bool DeleteTreeCount(const std::wstring& path, int& files, long long& bytes)
{
    DWORD attr = GetFileAttributesW(LPth(path).c_str());
    if (attr == INVALID_FILE_ATTRIBUTES) return true;
    if (!(attr & FILE_ATTRIBUTE_DIRECTORY))
    {
        long long sz = FileSizeL(path); if (sz > 0) bytes += sz;
        SetFileAttributesW(LPth(path).c_str(), FILE_ATTRIBUTE_NORMAL);
        if (DeleteFileW(LPth(path).c_str())) { files++; return true; }
        return false;
    }
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(LPth(JoinPath(path, L"*")).c_str(), &fd);
    if (h != INVALID_HANDLE_VALUE)
    {
        std::vector<std::wstring> names;
        do { if (wcscmp(fd.cFileName, L".") && wcscmp(fd.cFileName, L"..")) names.push_back(fd.cFileName); } while (FindNextFileW(h, &fd));
        FindClose(h);
        for (auto& n : names) DeleteTreeCount(JoinPath(path, n), files, bytes);
    }
    SetFileAttributesW(LPth(path).c_str(), FILE_ATTRIBUTE_NORMAL);
    RemoveDirectoryW(LPth(path).c_str());
    return !DirExistsL(path);
}

static WorkerResult DoClean(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep)
{
    (void)root;
    WorkerResult r;
    std::wstring gameDir = CleanPath(gameDirIn);
    Log(L"Запуск очистки папки игры. Установщик: " + ExePath());
    Log(L"Лог: " + g_logPath);
    if (IsGameRunning())
    {
        r.title = L"Palworld запущен";
        r.msg = L"Игра сейчас запущена. Закрой Palworld и нажми «Очистить игру» ещё раз.";
        Log(L"ОШИБКА: Palworld-Win64-Shipping.exe запущен");
        return r;
    }
    if (!LooksLikeGameDir(gameDir))
    {
        r.title = L"Папка игры не найдена";
        r.msg = L"В выбранной папке нет Palworld. Укажи папку игры кнопкой «Обзор…».";
        Log(L"ОШИБКА: неверная папка игры: " + gameDir);
        return r;
    }
    if (!GameDirWritable(gameDir))
    {
        r.title = L"Нет прав на запись";
        r.msg = L"Нет прав на запись в папку игры. Запусти установщик от имени администратора и повтори очистку.";
        Log(L"ОШИБКА: папка игры не доступна для записи");
        return r;
    }
    Log(L"Папка игры: " + gameDir);

    int files = 0; long long bytes = 0; int items = 0;
    rep.progress(0, 0);

    auto killPath = [&](const std::wstring& rel, const std::wstring& what)
    {
        std::wstring p = JoinPath(gameDir, rel);
        DWORD a = GetFileAttributesW(LPth(p).c_str());
        if (a == INVALID_FILE_ATTRIBUTES) return;
        rep.status(L"Удаляю: " + what + L"…");
        int f0 = files; long long b0 = bytes;
        bool ok = DeleteTreeCount(p, files, bytes);
        Log((ok ? L"Удалено: " : L"НЕ ПОЛНОСТЬЮ удалено: ") + rel + L" [" + what + L"] — " + std::to_wstring(files - f0) + L" файл(ов), " + std::to_wstring((bytes - b0) / (1024 * 1024)) + L" МБ");
        items++;
        if (rep.info) rep.info(L"удалено файлов: " + std::to_wstring(files));
    };

    // 1. UE4SS и все моды на его основе (PalworldExtended, PalSchema, PalboxUI, HUDLocator и любые другие)
    killPath(L"Pal\\Binaries\\Win64\\ue4ss", L"UE4SS и все моды");
    killPath(L"Pal\\Binaries\\Win64\\Mods", L"старая папка Mods");
    // 2. DLL-загрузчики модов (прокси-библиотеки)
    const wchar_t* proxies[] = { L"dwmapi.dll", L"xinput1_3.dll", L"xinput9_1_0.dll", L"winmm.dll", L"version.dll", L"dxgi.dll",
                                L"dinput8.dll", L"dsound.dll", L"msimg32.dll", L"iphlpapi.dll", L"winhttp.dll", L"wininet.dll", L"UE4SS.dll" };
    for (auto* px : proxies) killPath(std::wstring(L"Pal\\Binaries\\Win64\\") + px, L"загрузчик модов (DLL)");
    // 3. пак-моды
    killPath(L"Pal\\Content\\Paks\\~mods", L"пак-моды ~mods");
    killPath(L"Pal\\Content\\Paks\\LogicMods", L"LogicMods");
    // 4. посторонние pak-файлы в корне Paks (ванильные: Pal-Windows*, pakchunk*, global*)
    {
        std::wstring paksDir = JoinPath(gameDir, L"Pal\\Content\\Paks");
        WIN32_FIND_DATAW fd;
        HANDLE h = FindFirstFileW(LPth(JoinPath(paksDir, L"*")).c_str(), &fd);
        if (h != INVALID_HANDLE_VALUE)
        {
            std::vector<std::wstring> extra;
            do
            {
                if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) continue;
                std::wstring nm = fd.cFileName, low = Lower(nm);
                if (!(EndsWithI(low, L".pak") || EndsWithI(low, L".ucas") || EndsWithI(low, L".utoc") || EndsWithI(low, L".sig"))) continue;
                if (low.rfind(L"pal-windows", 0) == 0 || low.rfind(L"pakchunk", 0) == 0 || low.rfind(L"global", 0) == 0) continue;
                extra.push_back(nm);
            } while (FindNextFileW(h, &fd));
            FindClose(h);
            for (auto& nm : extra) killPath(L"Pal\\Content\\Paks\\" + nm, L"лишний pak в Paks");
        }
    }
    // 5. подпапки в корневой Mods (моды из мастерской), PalModSettings.ini — родной конфиг игры, не трогаем
    {
        std::wstring modsRoot = JoinPath(gameDir, L"Mods");
        if (DirExistsL(modsRoot))
        {
            WIN32_FIND_DATAW fd;
            HANDLE h = FindFirstFileW(LPth(JoinPath(modsRoot, L"*")).c_str(), &fd);
            if (h != INVALID_HANDLE_VALUE)
            {
                std::vector<std::wstring> subs;
                do { if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && wcscmp(fd.cFileName, L".") && wcscmp(fd.cFileName, L"..")) subs.push_back(fd.cFileName); } while (FindNextFileW(h, &fd));
                FindClose(h);
                for (auto& s : subs) killPath(L"Mods\\" + s, L"мод из папки Mods");
            }
        }
    }
    // 6. служебные файлы установщика
    killPath(L"_PWE_ClientPack_installed.txt", L"манифест установщика");
    killPath(L"_PWE_ClientPack_state.txt", L"состояние автообновления");
    {
        WIN32_FIND_DATAW fd;
        HANDLE h = FindFirstFileW(LPth(JoinPath(gameDir, L"_PWE_ClientPack_Backup_*")).c_str(), &fd);
        if (h != INVALID_HANDLE_VALUE)
        {
            std::vector<std::wstring> names;
            do { if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) names.push_back(fd.cFileName); } while (FindNextFileW(h, &fd));
            FindClose(h);
            for (auto& n : names) killPath(n, L"бэкап установщика");
        }
    }
    // 7. подчистить опустевшие папки
    rep.status(L"Убираю пустые папки…");
    {
        const wchar_t* bases[] = { L"Pal\\Content\\Paks", L"Pal\\Binaries\\Win64" };
        for (auto* b : bases) { std::wstring d = JoinPath(gameDir, b); if (DirExistsL(d)) PruneEmptyDirs(d); }
    }

    long long mb = bytes / (1024 * 1024);
    rep.status(L"Готово!");
    rep.progress(1, 1);
    if (items == 0)
    {
        Log(L"Очистка: модов и посторонних файлов не найдено.");
        r.ok = true;
        r.title = L"Папка игры уже чистая";
        r.msg = L"Модов и посторонних файлов не найдено.";
        return r;
    }
    Log(L"Очистка завершена: удалено файлов " + std::to_wstring(files) + L", освобождено " + std::to_wstring(mb) + L" МБ.");
    r.ok = true;
    r.title = L"Папка игры очищена";
    r.msg = L"Удалено файлов: " + std::to_wstring(files) + L" (~" + std::to_wstring(mb) + L" МБ).";
    return r;
}

// ------------------------------------------------------------------ интерфейс (Win32 + GDI+, слоёное окно)
static const int WM_APP_PROG = WM_APP + 1;
static const int WM_APP_DONE = WM_APP + 2;
static const int WM_APP_UPD = WM_APP + 4;
struct ProgMsg { std::wstring status, info; int done = 0, total = 0; };

static const float CW = 780.0f;      // логическая ширина контента
static const float CH = 600.0f;      // логическая высота контента
static const float SHADOW = 20.0f;   // поле под тень

static HWND g_hwnd = nullptr;
static HINSTANCE g_hInst = nullptr;
static Bitmap* g_iconBmp = nullptr;
static std::wstring g_gameDir;
static std::wstring g_status = L"Готов к установке";
static std::wstring g_progInfo;
static int g_done = 0, g_total = 0;
static int g_state = 0;           // 0 idle, 1 working, 2 done-ok, 3 error
static int g_hover = -1;
static bool g_tracking = false;
static int g_autoOp = 0;          // 0 install, 1 uninstall, 2 clean
static bool g_autoStart = false;
static std::thread g_worker;

static int g_lastOp = 0;
enum { BTN_INSTALL = 1, BTN_UNINSTALL = 2, BTN_BROWSE = 3, BTN_EXIT = 4, BTN_CLEAN = 5, BTN_MIN = 6, BTN_CLOSE = 7, BTN_UPDATE = 8 };
enum { OP_INSTALL = 0, OP_UNINSTALL = 1, OP_CLEAN = 2, OP_UPDATE = 3, OP_ONLINE = 4 };

static const wchar_t* kClassName = L"PWESetupWindow";

static bool InRect(const RectF& r, int x, int y)
{
    return x >= r.X && x <= r.X + r.Width && y >= r.Y && y <= r.Y + r.Height;
}

static void DrawTextLeft(Graphics& g, const std::wstring& s, Font& f, Brush& br, float x, float y, float w, float h, StringAlignment al = StringAlignmentNear, StringTrimming tr = StringTrimmingEllipsisCharacter)
{
    StringFormat sf; sf.SetAlignment(al); sf.SetLineAlignment(StringAlignmentCenter); sf.SetTrimming(tr); sf.SetFormatFlags(StringFormatFlagsNoWrap);
    RectF rc(x, y, w, h);
    g.DrawString(s.c_str(), (INT)s.size(), &f, rc, &sf, &br);
}

static void RoundRectPath(GraphicsPath& p, const RectF& r, float rad)
{
    float d = rad * 2;
    if (d > r.Width) d = r.Width;
    if (d > r.Height) d = r.Height;
    if (d <= 0) { p.AddRectangle(r); return; }
    p.AddArc(r.X, r.Y, d, d, 180, 90);
    p.AddArc(r.X + r.Width - d, r.Y, d, d, 270, 90);
    p.AddArc(r.X + r.Width - d, r.Y + r.Height - d, d, d, 0, 90);
    p.AddArc(r.X, r.Y + r.Height - d, d, d, 90, 90);
    p.CloseFigure();
}
static void FillRound(Graphics& g, const RectF& r, float rad, Brush* br, Pen* pen = nullptr)
{
    GraphicsPath p; RoundRectPath(p, r, rad);
    if (br) g.FillPath(br, &p);
    if (pen) g.DrawPath(pen, &p);
}
static void FillRadial(Graphics& g, float cx, float cy, float rx, float ry, const Color& center, const Color& edge)
{
    GraphicsPath p; p.AddEllipse(cx - rx, cy - ry, rx * 2, ry * 2);
    PathGradientBrush pg(&p);
    pg.SetCenterPoint(PointF(cx, cy));
    pg.SetCenterColor(center);
    Color cols[] = { edge };
    int n = 1;
    pg.SetSurroundColors(cols, &n);
    g.FillPath(&pg, &p);
}

struct Layout
{
    RectF content, bMin, bClose, banner, bUpdate, field, browse, bar, log, bInstall, bUninstall, bClean, bExit;
    float statusY = 0, footerY = 0;
};
static Layout GetLayout(int W, int H)
{
    (void)W; (void)H;
    Layout L;
    float o = S(SHADOW);
    auto R = [&](float x, float y, float w, float h) { return RectF(o + S(x), o + S(y), S(w), S(h)); };
    L.content = R(0, 0, CW, CH);
    L.bClose = R(CW - 18 - 36, 13, 36, 30);
    L.bMin = R(CW - 18 - 36 - 38, 13, 36, 30);
    float m = 28;
    L.banner = R(m, 100, CW - 2 * m, 42);
    L.bUpdate = R(CW - m - 12 - 126, 106, 126, 30);
    float bw = 150, gap = 10, fh = 44, fy = 174;
    L.field = R(m, fy, CW - 2 * m - bw - gap, fh);
    L.browse = R(CW - m - bw, fy, bw, fh);
    L.bar = R(m, 264, CW - 2 * m, 10);
    L.log = R(m, 290, CW - 2 * m, 200);
    L.bInstall = R(m, 506, 224, 46);
    L.bUninstall = R(m + 224 + 10, 506, 148, 46);
    L.bClean = R(m + 224 + 10 + 148 + 10, 506, 192, 46);
    L.bExit = R(CW - m - 112, 506, 112, 46);
    L.statusY = o + S(232);
    L.footerY = o + S(566);
    return L;
}

static int HitTest(const Layout& L, POINT pt)
{
    if (InRect(L.bInstall, pt.x, pt.y)) return BTN_INSTALL;
    if (InRect(L.bUninstall, pt.x, pt.y)) return BTN_UNINSTALL;
    if (InRect(L.bClean, pt.x, pt.y)) return BTN_CLEAN;
    if (InRect(L.browse, pt.x, pt.y)) return BTN_BROWSE;
    if (InRect(L.bExit, pt.x, pt.y)) return BTN_EXIT;
    if (InRect(L.bMin, pt.x, pt.y)) return BTN_MIN;
    if (InRect(L.bClose, pt.x, pt.y)) return BTN_CLOSE;
    if (InRect(L.bUpdate, pt.x, pt.y)) return BTN_UPDATE;
    return -1;
}

static void PaintWindow(HWND hwnd)
{
    RECT rc; GetClientRect(hwnd, &rc);
    int W = rc.right, H = rc.bottom;
    if (W <= 0 || H <= 0) return;

    HDC hdcScreen = GetDC(nullptr);
    HDC hdcMem = CreateCompatibleDC(hdcScreen);
    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = W;
    bmi.bmiHeader.biHeight = -H;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    void* bits = nullptr;
    HBITMAP hbm = CreateDIBSection(hdcMem, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (!hbm) { DeleteDC(hdcMem); ReleaseDC(nullptr, hdcScreen); return; }
    HGDIOBJ old = SelectObject(hdcMem, hbm);
    memset(bits, 0, (size_t)W * H * 4);

    {
        Bitmap bmp(W, H, W * 4, PixelFormat32bppPARGB, (BYTE*)bits);
        Graphics g(&bmp);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
        g.SetPixelOffsetMode(PixelOffsetModeHalf);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);

        Layout L = GetLayout(W, H);
        float o = S(SHADOW);

        // --- стеклянная подложка (путь нужен и для тени)
        GraphicsPath clip; RoundRectPath(clip, L.content, S(18));

        // --- мягкая тень под окном (только снаружи контента, чтобы не темнить стекло)
        {
            int shPx = (int)S(SHADOW);
            Region full; full.MakeInfinite();
            full.Exclude(&clip);
            g.SetClip(&full);
            for (int i = shPx; i >= 1; i--)
            {
                float t = (float)i / (float)shPx;
                int a = (int)(110.0f * powf(1.0f - t, 2.4f));
                if (a <= 0) continue;
                SolidBrush sb(Color(a, 0, 0, 0));
                GraphicsPath p;
                RoundRectPath(p, RectF(L.content.X - i, L.content.Y - i + S(3), L.content.Width + 2 * i, L.content.Height + 2 * i), S(18) + i);
                g.FillPath(&sb, &p);
            }
            g.ResetClip();
        }

        g.SetClip(&clip);
        {
            LinearGradientBrush bg(PointF(0, L.content.Y), PointF(0, L.content.Y + L.content.Height), Color(170, 10, 14, 34), Color(194, 15, 21, 50));
            g.FillRectangle(&bg, L.content);
            FillRadial(g, L.content.X + S(70), L.content.Y - S(50), S(440), S(310), Color(105, 56, 138, 255), Color(0, 56, 138, 255));
            FillRadial(g, L.content.X + L.content.Width - S(30), L.content.Y + L.content.Height + S(40), S(480), S(340), Color(112, 146, 88, 255), Color(0, 146, 88, 255));
            FillRadial(g, L.content.X + L.content.Width * 0.55f, L.content.Y + S(110), S(300), S(160), Color(38, 40, 150, 255), Color(0, 40, 150, 255));
        }
        g.ResetClip();
        {
            // тонкая светящаяся рамка
            LinearGradientBrush penBrush(PointF(0, L.content.Y), PointF(0, L.content.Y + L.content.Height), Color(96, 255, 255, 255), Color(22, 255, 255, 255));
            Pen bp(&penBrush, S(1.2f));
            g.DrawPath(&bp, &clip);
        }

        FontFamily fam(L"Segoe UI");
        FontFamily famMono(L"Consolas");
        Font fTitle(&fam, S(25), FontStyleBold, UnitPixel);
        Font fSub(&fam, S(12), FontStyleRegular, UnitPixel);
        Font fLabel(&fam, S(10.5f), FontStyleBold, UnitPixel);
        Font fField(&fam, S(13), FontStyleRegular, UnitPixel);
        Font fBtn(&fam, S(14.5f), FontStyleBold, UnitPixel);
        Font fBtn2(&fam, S(13.5f), FontStyleRegular, UnitPixel);
        Font fStatus(&fam, S(15), FontStyleBold, UnitPixel);
        Font fPct(&fam, S(12), FontStyleRegular, UnitPixel);
        Font fFoot(&fam, S(10.5f), FontStyleRegular, UnitPixel);
        Font fLog(&famMono, S(11), FontStyleRegular, UnitPixel);
        Font fBanner(&fam, S(12.5f), FontStyleBold, UnitPixel);

        SolidBrush brTitle(Color(255, 243, 247, 255));
        SolidBrush brSub(Color(255, 154, 176, 220));
        SolidBrush brLabel(Color(255, 143, 165, 214));
        SolidBrush brField(Color(255, 232, 238, 252));
        SolidBrush brFoot(Color(255, 114, 133, 178));
        SolidBrush brLog(Color(255, 168, 186, 222));
        SolidBrush brLogTime(Color(255, 98, 116, 158));

        // --- шапка: иконка + название
        float ix = L.content.X + S(26), iy = L.content.Y + S(20), isz = S(46);
        FillRadial(g, ix + isz * 0.5f, iy + isz * 0.5f, S(56), S(56), Color(78, 96, 180, 255), Color(0, 96, 180, 255));
        if (g_iconBmp) g.DrawImage(g_iconBmp, RectF(ix, iy, isz, isz));
        DrawTextLeft(g, L"Palworld Extended", fTitle, brTitle, L.content.X + S(84), L.content.Y + S(18), S(480), S(34), StringAlignmentNear, StringTrimmingNone);
        DrawTextLeft(g, L"Установщик модпака  ·  Palworld build 6044  ·  Aurora + UE4SS", fSub, brSub, L.content.X + S(85), L.content.Y + S(52), S(520), S(18), StringAlignmentNear, StringTrimmingNone);

        // --- кнопки окна (свернуть / закрыть)
        auto drawCap = [&](const RectF& r, int id, bool close)
        {
            bool hov = (g_hover == id) && (close ? g_state != 1 : true);
            if (hov)
            {
                SolidBrush hb(close ? Color(235, 232, 72, 86) : Color(34, 255, 255, 255));
                FillRound(g, r, S(9), &hb);
            }
            Pen pen(Color(255, hov ? 255 : 186, hov ? 255 : 202, hov ? 255 : 234), S(1.6f));
            pen.SetStartCap(LineCapRound); pen.SetEndCap(LineCapRound);
            float cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2, k = S(4.6f);
            if (close) { g.DrawLine(&pen, cx - k, cy - k, cx + k, cy + k); g.DrawLine(&pen, cx - k, cy + k, cx + k, cy - k); }
            else g.DrawLine(&pen, cx - k, cy, cx + k, cy);
        };
        drawCap(L.bMin, BTN_MIN, false);
        drawCap(L.bClose, BTN_CLOSE, true);

        // --- разделитель под шапкой
        {
            LinearGradientBrush dl(PointF(L.content.X + S(28), 0), PointF(L.content.X + L.content.Width - S(28), 0), Color(0, 255, 255, 255), Color(46, 255, 255, 255));
            Color cols[] = { Color(10, 255, 255, 255), Color(44, 255, 255, 255), Color(10, 255, 255, 255) };
            REAL pos[] = { 0.0f, 0.5f, 1.0f };
            dl.SetInterpolationColors(cols, pos, 3);
            Pen dp(&dl, S(1));
            g.DrawLine(&dp, L.content.X + S(28), L.content.Y + S(90), L.content.X + L.content.Width - S(28), L.content.Y + S(90));
        }

        // --- папка игры
        DrawTextLeft(g, L"ПАПКА ИГРЫ", fLabel, brLabel, L.content.X + S(30), L.content.Y + S(154), S(300), S(16), StringAlignmentNear, StringTrimmingNone);
        {
            SolidBrush fb(Color(86, 5, 8, 22));
            Pen fp(Color(42, 255, 255, 255), S(1));
            FillRound(g, L.field, S(12), &fb, &fp);
            std::wstring shown = g_gameDir.empty() ? L"Palworld не найден — нажми «Обзор…»" : g_gameDir;
            SolidBrush tb(g_gameDir.empty() ? Color(255, 140, 158, 196) : Color(255, 232, 238, 252));
            DrawTextLeft(g, shown, fField, tb, L.field.X + S(14), L.field.Y, L.field.Width - S(28), L.field.Height, StringAlignmentNear, g_gameDir.empty() ? StringTrimmingEllipsisCharacter : StringTrimmingEllipsisPath);
        }

        bool busy = (g_state == 1);

        // --- кнопки-пилюли
        auto drawBtn = [&](const RectF& r, int id, const std::wstring& label, int style, bool enabled)
        {
            bool hov = (g_hover == id) && enabled;
            float rad = S(12);
            if (style == 0)
            {
                if (enabled)
                {
                    FillRadial(g, r.X + r.Width * 0.32f, r.Y + r.Height * 0.5f, r.Width * 0.72f, r.Height * 1.5f, Color(hov ? 78 : 46, 70, 220, 255), Color(0, 70, 220, 255));
                    Color c1 = hov ? Color(255, 132, 240, 255) : Color(255, 60, 226, 255);
                    Color c2 = hov ? Color(255, 188, 160, 255) : Color(255, 150, 122, 255);
                    LinearGradientBrush b(PointF(r.X, r.Y), PointF(r.X + r.Width, r.Y + r.Height), c1, c2);
                    FillRound(g, r, rad, &b);
                    Pen hp(Color(110, 255, 255, 255), S(1));
                    GraphicsPath rp; RoundRectPath(rp, RectF(r.X + S(1), r.Y + S(1), r.Width - S(2), r.Height - S(2)), rad - S(1));
                    g.DrawPath(&hp, &rp);
                    SolidBrush tb(Color(255, 8, 14, 34));
                    DrawTextLeft(g, label, fBtn, tb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
                }
                else
                {
                    SolidBrush b(Color(64, 120, 140, 190));
                    FillRound(g, r, rad, &b);
                    SolidBrush tb(Color(255, 150, 168, 200));
                    DrawTextLeft(g, label, fBtn, tb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
                }
            }
            else if (style == 1)
            {
                SolidBrush b(hov ? Color(58, 255, 255, 255) : Color(26, 255, 255, 255));
                Pen p(Color(255, hov ? 110 : 54, hov ? 122 : 64, hov ? 164 : 100), S(1));
                FillRound(g, r, rad, &b, &p);
                SolidBrush tb(Color(255, enabled ? (hov ? 250 : 224) : 110, enabled ? (hov ? 252 : 232) : 124, enabled ? 255 : 162));
                DrawTextLeft(g, label, fBtn2, tb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
            }
            else if (style == 3)
            {
                // «Очистить игру»: спокойная, при наведении — красноватая
                SolidBrush b(hov ? Color(64, 255, 96, 110) : Color(26, 255, 255, 255));
                Pen p(hov ? Color(205, 255, 112, 126) : Color(255, 78, 92, 116), S(1));
                FillRound(g, r, rad, &b, &p);
                SolidBrush tb(hov ? Color(255, 255, 192, 198) : Color(255, 234, 204, 210));
                DrawTextLeft(g, label, fBtn2, tb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
            }
            else
            {
                if (hov) { SolidBrush b(Color(34, 255, 255, 255)); FillRound(g, r, rad, &b); }
                SolidBrush tb(Color(255, enabled ? (hov ? 236 : 178) : 100, enabled ? (hov ? 242 : 194) : 112, enabled ? (hov ? 255 : 224) : 150));
                DrawTextLeft(g, label, fBtn2, tb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
            }
        };
        // --- баннер обновлений (GitHub)
        {
            int bs; // 0 проверка, 1 последняя версия, 2 есть обновление, 3 ошибка, 4 идёт обновление
            if (g_state == 1 && (g_lastOp == OP_UPDATE || g_lastOp == OP_ONLINE)) bs = 4;
            else if (g_checking.load() || !g_upd.done) bs = 0;
            else if (g_upd.error) bs = 3;
            else if (g_upd.available) bs = 2;
            else bs = 1;

            Color fill, border, txtc, circ;
            std::wstring text, btnLabel;
            bool btnPrimary = false, btnEnabled = true;
            if (bs == 0)
            {
                fill = Color(38, 255, 255, 255); border = Color(42, 255, 255, 255); txtc = Color(255, 176, 192, 226); circ = Color(255, 120, 140, 192);
                text = L"Проверяю обновления на GitHub…"; btnLabel = L"Проверяю…"; btnEnabled = false;
            }
            else if (bs == 1)
            {
                fill = Color(30, 60, 220, 140); border = Color(72, 90, 230, 160); txtc = Color(255, 190, 244, 214); circ = Color(255, 110, 232, 170);
                text = L"Установлена последняя версия — v" + g_upd.version; btnLabel = L"Проверить";
            }
            else if (bs == 2)
            {
                fill = Color(54, 50, 150, 255); border = Color(130, 90, 200, 255); txtc = Color(255, 244, 248, 255); circ = Color(255, 110, 225, 255);
                text = L"Доступно обновление v" + g_upd.version;
                if (g_upd.files > 0) text += L"  ·  файлов: " + std::to_wstring(g_upd.files) + L", " + FmtSize(g_upd.bytes);
                else if (g_upd.launcherNew) text += L"  ·  обновление лаунчера";
                btnLabel = L"Обновить"; btnPrimary = true;
            }
            else if (bs == 3)
            {
                fill = Color(42, 255, 170, 90); border = Color(86, 255, 180, 100); txtc = Color(255, 255, 214, 168); circ = Color(255, 255, 190, 110);
                text = g_upd.needGameDir ? g_upd.err : (L"GitHub: " + g_upd.err); btnLabel = L"Проверить";
            }
            else
            {
                fill = Color(46, 50, 150, 255); border = Color(100, 90, 200, 255); txtc = Color(255, 244, 248, 255); circ = Color(255, 110, 225, 255);
                text = (g_lastOp == OP_ONLINE) ? L"Устанавливаю модпак из интернета…" : L"Обновляю модпак с GitHub…"; btnLabel = (g_lastOp == OP_ONLINE) ? L"Устанавливаю…" : L"Обновляю…"; btnEnabled = false;
            }
            SolidBrush fb(fill); Pen bp(border, S(1));
            FillRound(g, L.banner, S(12), &fb, &bp);
            // кружок со стрелкой вверх
            float cx = L.banner.X + S(24), cy = L.banner.Y + L.banner.Height / 2;
            SolidBrush cb(circ); g.FillEllipse(&cb, cx - S(11), cy - S(11), S(22), S(22));
            Pen ap(Color(255, 10, 16, 40), S(1.9f)); ap.SetStartCap(LineCapRound); ap.SetEndCap(LineCapRound);
            g.DrawLine(&ap, cx, cy + S(4.6f), cx, cy - S(4.6f));
            g.DrawLine(&ap, cx - S(4.2f), cy - S(0.4f), cx, cy - S(4.6f));
            g.DrawLine(&ap, cx + S(4.2f), cy - S(0.4f), cx, cy - S(4.6f));
            SolidBrush tb(txtc);
            DrawTextLeft(g, text, fBanner, tb, L.banner.X + S(46), L.banner.Y, L.banner.Width - S(46) - S(150), L.banner.Height, StringAlignmentNear, StringTrimmingEllipsisCharacter);
            // кнопка баннера
            {
                bool hov = (g_hover == BTN_UPDATE) && btnEnabled;
                RectF r = L.bUpdate;
                if (btnPrimary)
                {
                    FillRadial(g, r.X + r.Width * 0.35f, r.Y + r.Height * 0.5f, r.Width * 0.7f, r.Height * 1.6f, Color(hov ? 80 : 48, 70, 220, 255), Color(0, 70, 220, 255));
                    LinearGradientBrush b(PointF(r.X, r.Y), PointF(r.X + r.Width, r.Y + r.Height), hov ? Color(255, 132, 240, 255) : Color(255, 60, 226, 255), hov ? Color(255, 188, 160, 255) : Color(255, 150, 122, 255));
                    FillRound(g, r, S(9), &b);
                    SolidBrush btb(Color(255, 8, 14, 34));
                    DrawTextLeft(g, btnLabel, fBanner, btb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
                }
                else
                {
                    SolidBrush b(hov ? Color(62, 255, 255, 255) : Color(26, 255, 255, 255));
                    Pen p(Color(255, hov ? 120 : 60, hov ? 130 : 70, hov ? 170 : 110), S(1));
                    FillRound(g, r, S(9), &b, &p);
                    SolidBrush btb(Color(255, btnEnabled ? (hov ? 250 : 226) : 120, btnEnabled ? (hov ? 252 : 234) : 134, btnEnabled ? 255 : 172));
                    DrawTextLeft(g, btnLabel, fBanner, btb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingNone);
                }
            }
        }

        drawBtn(L.browse, BTN_BROWSE, L"Обзор…", 1, !busy);

        // --- статус
        {
            Color sc = Color(255, 192, 206, 238);
            if (g_state == 2) sc = Color(255, 122, 240, 180);
            else if (g_state == 3) sc = Color(255, 255, 118, 136);
            else if (g_state == 1) sc = Color(255, 228, 238, 255);
            SolidBrush sb(sc);
            bool haveInfo = (g_state == 1 && !g_progInfo.empty());
            float infoW = S(310);
            DrawTextLeft(g, g_status, fStatus, sb, L.content.X + S(30), L.statusY, haveInfo ? (L.content.Width - S(60) - infoW) : S(600), S(22), StringAlignmentNear, StringTrimmingEllipsisCharacter);
            if (haveInfo)
            {
                SolidBrush ib(Color(255, 176, 194, 232));
                DrawTextLeft(g, g_progInfo, fPct, ib, L.content.X + L.content.Width - S(30) - infoW, L.statusY, infoW, S(22), StringAlignmentFar, StringTrimmingNone);
            }
            else if (g_state == 1 && g_total > 0)
            {
                wchar_t b[32]; swprintf_s(b, L"%d%%", (int)((long long)g_done * 100 / g_total));
                SolidBrush pb(Color(255, 160, 178, 218));
                DrawTextLeft(g, b, fPct, pb, L.content.X + L.content.Width - S(30) - S(80), L.statusY, S(80), S(22), StringAlignmentFar, StringTrimmingNone);
            }
        }

        // --- прогресс-бар
        {
            SolidBrush track(Color(96, 3, 5, 16));
            Pen tp(Color(44, 255, 255, 255), S(1));
            FillRound(g, L.bar, S(5), &track, &tp);
            float frac = 0;
            if (g_total > 0) frac = (float)g_done / (float)g_total;
            if (g_state == 2) frac = 1.0f;
            GraphicsPath clipBar; RoundRectPath(clipBar, L.bar, S(5));
            g.SetClip(&clipBar);
            if (g_state == 1 && g_total <= 0)
            {
                float segW = L.bar.Width * 0.34f;
                float phase = (float)(GetTickCount64() % 1500) / 1500.0f;
                float x = L.bar.X - segW + (L.bar.Width + segW) * phase;
                LinearGradientBrush fill(PointF(x, 0), PointF(x + segW, 0), Color(0, 53, 226, 255), Color(0, 155, 123, 255));
                Color cols[] = { Color(0, 60, 226, 255), Color(255, 96, 226, 255), Color(255, 165, 130, 255), Color(0, 155, 123, 255) };
                REAL pos[] = { 0.0f, 0.28f, 0.72f, 1.0f };
                fill.SetInterpolationColors(cols, pos, 4);
                g.FillRectangle(&fill, x, L.bar.Y, segW, L.bar.Height);
            }
            else if (frac > 0.001f)
            {
                float w = L.bar.Width * frac;
                if (w < S(10)) w = S(10);
                if (w > L.bar.Width) w = L.bar.Width;
                LinearGradientBrush fill(PointF(L.bar.X, 0), PointF(L.bar.X + L.bar.Width, 0), Color(255, 60, 226, 255), Color(255, 160, 128, 255));
                g.FillRectangle(&fill, L.bar.X, L.bar.Y, w, L.bar.Height);
            }
            g.ResetClip();
        }

        // --- лог
        {
            SolidBrush lb(Color(126, 4, 7, 20));
            Pen lp(Color(38, 255, 255, 255), S(1));
            FillRound(g, L.log, S(14), &lb, &lp);
            GraphicsPath clipLog; RoundRectPath(clipLog, L.log, S(14));
            g.SetClip(&clipLog);
            std::vector<std::wstring> lines;
            { std::lock_guard<std::mutex> lk(g_logMx); lines = g_logLines; }
            float lineH = S(17.0f);
            int maxLines = (int)((L.log.Height - S(16)) / lineH);
            if (maxLines < 1) maxLines = 1;
            int start = (int)lines.size() - maxLines; if (start < 0) start = 0;
            float y = L.log.Y + S(8);
            float timeW = S(128);
            for (int i = start; i < (int)lines.size(); i++)
            {
                const std::wstring& s = lines[i];
                if (s.size() > 20 && s[19] == L' ')
                {
                    DrawTextLeft(g, s.substr(0, 19), fLog, brLogTime, L.log.X + S(14), y, timeW, lineH, StringAlignmentNear, StringTrimmingNone);
                    DrawTextLeft(g, s.substr(20), fLog, brLog, L.log.X + S(14) + timeW + S(8), y, L.log.Width - S(36) - timeW - S(8), lineH, StringAlignmentNear, StringTrimmingEllipsisCharacter);
                }
                else
                {
                    DrawTextLeft(g, s, fLog, brLog, L.log.X + S(14), y, L.log.Width - S(28), lineH, StringAlignmentNear, StringTrimmingEllipsisCharacter);
                }
                y += lineH;
            }
            g.ResetClip();
        }

        // --- кнопки действий
        drawBtn(L.bInstall, BTN_INSTALL, L"Установить", 0, !busy);
        drawBtn(L.bUninstall, BTN_UNINSTALL, L"Удалить", 1, !busy);
        drawBtn(L.bClean, BTN_CLEAN, L"Очистить игру", 3, !busy);
        drawBtn(L.bExit, BTN_EXIT, busy ? L"Подожди…" : L"Закрыть", 2, !busy);

        // --- подпись
        DrawTextLeft(g, L"v2.2.4", fFoot, brFoot, L.content.X + L.content.Width - S(30) - S(70), L.footerY, S(70), S(16), StringAlignmentFar, StringTrimmingNone);
    }

    RECT wr; GetWindowRect(hwnd, &wr);
    POINT ptDst{ wr.left, wr.top };
    SIZE sz{ W, H };
    POINT ptSrc{ 0, 0 };
    BLENDFUNCTION bf{ AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
    UpdateLayeredWindow(hwnd, hdcScreen, &ptDst, &sz, hdcMem, &ptSrc, 0, &bf, ULW_ALPHA);

    SelectObject(hdcMem, old);
    DeleteObject(hbm);
    DeleteDC(hdcMem);
    ReleaseDC(nullptr, hdcScreen);
}

static std::wstring BrowseFolder(HWND owner, const std::wstring& initial)
{
    std::wstring res;
    IFileOpenDialog* dlg = nullptr;
    if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dlg)))) return res;
    DWORD opts = 0; dlg->GetOptions(&opts);
    dlg->SetOptions(opts | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST);
    dlg->SetTitle(L"Выбери папку Palworld (где Palworld-Win64-Shipping.exe)");
    if (!initial.empty())
    {
        IShellItem* it = nullptr;
        if (SUCCEEDED(SHCreateItemFromParsingName(initial.c_str(), nullptr, IID_PPV_ARGS(&it)))) { dlg->SetFolder(it); it->Release(); }
    }
    if (SUCCEEDED(dlg->Show(owner)))
    {
        IShellItem* it = nullptr;
        if (SUCCEEDED(dlg->GetResult(&it)))
        {
            PWSTR p = nullptr;
            if (SUCCEEDED(it->GetDisplayName(SIGDN_FILESYSPATH, &p)) && p) { res = p; CoTaskMemFree(p); }
            it->Release();
        }
    }
    dlg->Release();
    return res;
}

static void StartWorker(int op, bool elevated)
{
    if (g_state == 1) return;
    if (g_gameDir.empty() || !LooksLikeGameDir(g_gameDir))
    {
        MessageBoxW(g_hwnd, L"Сначала выбери папку игры.", L"Palworld Extended", MB_ICONWARNING | MB_OK);
        return;
    }
    if (IsGameRunning())
    {
        MessageBoxW(g_hwnd, L"Palworld запущен — закрой игру и повтори.", L"Palworld Extended", MB_ICONWARNING | MB_OK);
        return;
    }
    if (!GameDirWritable(g_gameDir) && !elevated && !IsUserAnAdmin())
    {
        // перезапуск от администратора: сначала объясняем, что окно закроется и появится UAC
        std::wstring args = L"/elevated ";
        args += (op == OP_UPDATE) ? L"/update " : (op == OP_ONLINE) ? L"/online " : (op == OP_CLEAN) ? L"/clean " : (op == OP_UNINSTALL) ? L"/uninstall " : L"/install ";
        args += L"/game \"" + g_gameDir + L"\"";
        MessageBoxW(g_hwnd,
            L"Для записи в папку игры нужны права администратора.\n\nСейчас появится окно UAC — нажми «Да». Лаунчер закроется и откроется заново.",
            L"Palworld Extended — права администратора", MB_ICONINFORMATION | MB_OK);
        SHELLEXECUTEINFOW sei{}; sei.cbSize = sizeof(sei);
        sei.lpVerb = L"runas"; sei.lpFile = ExePath().c_str(); sei.lpParameters = args.c_str(); sei.nShow = SW_SHOWNORMAL;
        if (ShellExecuteExW(&sei)) { PostMessageW(g_hwnd, WM_CLOSE, 0, 0); return; }
        if (GetLastError() == ERROR_CANCELLED)
            MessageBoxW(g_hwnd, L"Запрос прав администратора отменён.", L"Palworld Extended", MB_ICONWARNING | MB_OK);
        else
            MessageBoxW(g_hwnd, L"Не удалось запросить права администратора.\nЗапусти PWE_Setup.exe от имени администратора.", L"Palworld Extended", MB_ICONERROR | MB_OK);
        return;
    }
    g_state = 1;
    g_lastOp = op;
    g_status = (op == OP_UNINSTALL) ? L"Удаляю модпак…" : (op == OP_CLEAN) ? L"Чищу папку игры…" : (op == OP_UPDATE) ? L"Обновляю модпак с GitHub…" : (op == OP_ONLINE) ? L"Устанавливаю модпак из интернета…" : L"Устанавливаю модпак…";
    g_done = 0; g_total = 0;
    g_progInfo.clear();
    { std::lock_guard<std::mutex> lk(g_logMx); g_logLines.clear(); }
    g_logStarted = false;
    InvalidateRect(g_hwnd, nullptr, FALSE);
    SetTimer(g_hwnd, 1, 33, nullptr);

    HWND hwnd = g_hwnd;
    std::wstring root = g_exeDir, payload = JoinPath(g_exeDir, L"payload"), game = g_gameDir;
    g_worker = std::thread([hwnd, op, root, payload, game]()
    {
        Reporter rep;
        rep.status = [&](const std::wstring& s)
        {
            if (g_quiet) return;
            auto* m = new ProgMsg(); m->status = s; m->done = -1; m->total = -1;
            PostMessageW(hwnd, WM_APP_PROG, 0, (LPARAM)m);
        };
        rep.progress = [&](int d, int t)
        {
            if (g_quiet) return;
            auto* m = new ProgMsg(); m->done = d; m->total = t;
            PostMessageW(hwnd, WM_APP_PROG, 1, (LPARAM)m);
        };
        rep.info = [&](const std::wstring& s)
        {
            if (g_quiet) return;
            auto* m = new ProgMsg(); m->info = s; m->done = -1; m->total = -1;
            PostMessageW(hwnd, WM_APP_PROG, 2, (LPARAM)m);
        };
        WorkerResult res;
        if (op == OP_UNINSTALL) res = DoUninstall(root, game, rep);
        else if (op == OP_CLEAN) res = DoClean(root, game, rep);
        else if (op == OP_UPDATE) res = DoUpdate(root, game, rep);
        else if (op == OP_ONLINE) res = DoOnlineInstall(root, game, rep);
        else res = DoInstall(root, payload, game, rep);
        if (!g_quiet)
        {
            auto* m = new WorkerResult(res);
            PostMessageW(hwnd, WM_APP_DONE, 0, (LPARAM)m);
        }
    });
}

static void StartCheck()
{
    if (g_checking.exchange(true)) return;
    if (g_checkThread.joinable()) g_checkThread.join();
    std::wstring game = g_gameDir;
    HWND hwnd = g_hwnd;
    g_checkThread = std::thread([game, hwnd]()
    {
        UpdateCheck u = DoCheck(game);
        u.done = true;
        g_upd = u;
        g_checking = false;
        if (hwnd) PostMessageW(hwnd, WM_APP_UPD, 0, 0);
    });
}

static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg)
    {
    case WM_CREATE:
        g_hwnd = hwnd;
        return 0;
    case WM_PAINT:
    {
        PAINTSTRUCT ps; BeginPaint(hwnd, &ps);
        PaintWindow(hwnd);
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_ERASEBKGND: return 1;
    case WM_TIMER:
        if (g_state == 1 && g_total <= 0) InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    case WM_NCHITTEST:
    {
        POINT pt{ GET_X_LPARAM(lp), GET_Y_LPARAM(lp) };
        ScreenToClient(hwnd, &pt);
        RECT rc; GetClientRect(hwnd, &rc);
        Layout L = GetLayout(rc.right, rc.bottom);
        if (!InRect(L.content, pt.x, pt.y)) return HTTRANSPARENT;
        if (InRect(L.bMin, pt.x, pt.y) || InRect(L.bClose, pt.x, pt.y)) return HTCLIENT;
        if (pt.y < L.content.Y + S(90)) return HTCAPTION;
        return HTCLIENT;
    }
    case WM_NCLBUTTONDBLCLK:
        return 0;
    case WM_MOUSEMOVE:
    {
        if (!g_tracking) { TRACKMOUSEEVENT t{ sizeof(t), TME_LEAVE, hwnd, 0 }; TrackMouseEvent(&t); g_tracking = true; }
        POINT pt{ GET_X_LPARAM(lp), GET_Y_LPARAM(lp) };
        RECT rc; GetClientRect(hwnd, &rc);
        int h = HitTest(GetLayout(rc.right, rc.bottom), pt);
        if (h != g_hover) { g_hover = h; InvalidateRect(hwnd, nullptr, FALSE); }
        return 0;
    }
    case WM_MOUSELEAVE:
        g_tracking = false; g_hover = -1; InvalidateRect(hwnd, nullptr, FALSE); return 0;
    case WM_SETCURSOR:
        if (LOWORD(lp) == HTCLIENT && g_hover >= 0) { SetCursor(LoadCursorW(nullptr, IDC_HAND)); return TRUE; }
        break;
    case WM_LBUTTONDOWN:
    {
        POINT pt{ GET_X_LPARAM(lp), GET_Y_LPARAM(lp) };
        RECT rc; GetClientRect(hwnd, &rc);
        int h = HitTest(GetLayout(rc.right, rc.bottom), pt);
        if (h == BTN_MIN) { ShowWindow(hwnd, SW_MINIMIZE); return 0; }
        if (h == BTN_CLOSE) { if (g_state != 1) PostMessageW(hwnd, WM_CLOSE, 0, 0); return 0; }
        if (g_state == 1) return 0;
        if (h == BTN_BROWSE)
        {
            std::wstring d = BrowseFolder(hwnd, g_gameDir);
            if (!d.empty())
            {
                if (LooksLikeGameDir(d)) { g_gameDir = d; g_status = L"Готов к установке"; g_state = 0; }
                else MessageBoxW(hwnd, L"В этой папке нет Palworld.", L"Palworld Extended", MB_ICONWARNING | MB_OK);
            }
            InvalidateRect(hwnd, nullptr, FALSE);
            if (!g_gameDir.empty()) StartCheck();
        }
        else if (h == BTN_INSTALL)
        {
            std::wstring payload = JoinPath(g_exeDir, L"payload");
            bool havePayload = FileExistsL(JoinPath(payload, L"Pal\\Binaries\\Win64\\ue4ss\\UE4SS.dll"));
            if (!havePayload)
            {
                int r = MessageBoxW(hwnd,
                    L"Установить модпак из интернета? (~1.3 ГБ)",
                    L"Palworld Extended — установка", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON1);
                if (r == IDYES) StartWorker(OP_ONLINE, false);
                return 0;
            }
            StartWorker(OP_INSTALL, false);
        }
        else if (h == BTN_UNINSTALL)
        {
            int r = MessageBoxW(hwnd, L"Удалить модпак из папки игры?", L"Palworld Extended — удаление", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON2);
            if (r == IDYES) StartWorker(OP_UNINSTALL, false);
        }
        else if (h == BTN_CLEAN)
        {
            int r = MessageBoxW(hwnd,
                L"Удалить все моды из папки игры?\nИгра вернётся к ванильному состоянию, сохранения не тронутся.",
                L"Palworld Extended — очистка игры", MB_ICONWARNING | MB_YESNO | MB_DEFBUTTON2);
            if (r == IDYES) StartWorker(OP_CLEAN, false);
        }
        else if (h == BTN_UPDATE)
        {
            if (g_checking.load()) return 0;
            if (g_upd.done && !g_upd.error && g_upd.available)
            {
                std::wstring msg = L"Обновить модпак до v" + g_upd.version + L"?";
                if (g_upd.files > 0) msg += L"\nФайлов: " + std::to_wstring(g_upd.files) + L", " + FmtSize(g_upd.bytes) + L".";
                if (g_upd.launcherNew) msg += L"\nОбновится и лаунчер.";
                if (MessageBoxW(hwnd, msg.c_str(), L"Palworld Extended — обновление", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON1) == IDYES)
                    StartWorker(OP_UPDATE, false);
            }
            else StartCheck();
            return 0;
        }
        else if (h == BTN_EXIT) PostMessageW(hwnd, WM_CLOSE, 0, 0);
        return 0;
    }
    case WM_APP_PROG:
    {
        auto* m = (ProgMsg*)lp;
        if (m)
        {
            if (wp == 2) g_progInfo = m->info;
            else
            {
                if (!m->status.empty()) g_status = m->status;
                if (m->total >= 0) { g_done = m->done; g_total = m->total; }
            }
            delete m;
            InvalidateRect(hwnd, nullptr, FALSE);
        }
        return 0;
    }
    case WM_APP_UPD:
        InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    case WM_APP_DONE:
    {
        auto* r = (WorkerResult*)lp;
        KillTimer(hwnd, 1);
        if (r)
        {
            g_state = r->ok ? 2 : 3;
            g_status = r->title;
            g_done = 0; g_total = 0;
            g_progInfo.clear();
            InvalidateRect(hwnd, nullptr, FALSE);
            MessageBoxW(hwnd, r->msg.c_str(), (L"Palworld Extended — " + r->title).c_str(), (r->ok ? MB_ICONINFORMATION : MB_ICONERROR) | MB_OK);
            delete r;
        }
        StartCheck();
        return 0;
    }
    case WM_CLOSE:
        if (g_state == 1) return 0;   // не закрывать во время работы
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

// ------------------------------------------------------------------ точка входа
struct Args
{
    bool install = false, uninstall = false, clean = false, update = false, online = false, check = false, quiet = false, elevated = false;
    std::wstring game, payload, log, repo;
};

static Args ParseArgs()
{
    Args a;
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    for (int i = 1; i < argc; i++)
    {
        std::wstring s = Lower(argv[i]);
        if (s == L"/install" || s == L"--install") a.install = true;
        else if (s == L"/uninstall" || s == L"--uninstall") a.uninstall = true;
        else if (s == L"/clean" || s == L"--clean") a.clean = true;
        else if (s == L"/update" || s == L"--update") a.update = true;
        else if (s == L"/online" || s == L"--online") a.online = true;
        else if (s == L"/check" || s == L"--check") a.check = true;
        else if ((s == L"/repo" || s == L"--repo") && i + 1 < argc) a.repo = argv[++i];
        else if (s == L"/quiet" || s == L"--quiet" || s == L"/silent") a.quiet = true;
        else if (s == L"/elevated") a.elevated = true;
        else if ((s == L"/game" || s == L"--game") && i + 1 < argc) a.game = argv[++i];
        else if ((s == L"/payload" || s == L"--payload") && i + 1 < argc) a.payload = argv[++i];
        else if ((s == L"/log" || s == L"--log") && i + 1 < argc) a.log = argv[++i];
    }
    if (argv) LocalFree(argv);
    return a;
}

static void InitLogPath(const std::wstring& forced)
{
    if (!forced.empty()) { g_logPath = forced; return; }
    g_logPath = JoinPath(g_exeDir, L"install_log.txt");
    HANDLE h = CreateFileW(g_logPath.c_str(), GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h != INVALID_HANDLE_VALUE) { CloseHandle(h); return; }
    wchar_t tmp[MAX_PATH]; GetTempPathW(MAX_PATH, tmp);
    g_logPath = JoinPath(tmp, L"PWE_install_log.txt");
}

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE, PWSTR, int)
{
    g_hInst = hInst;
    g_exeDir = ParentDir(ExePath());
    Args a = ParseArgs();
    g_quiet = a.quiet;
    if (!a.repo.empty())
    {
        g_repoBase = a.repo;
        if (!g_repoBase.empty() && g_repoBase.back() != L'/') g_repoBase += L'/';
    }
    InitLogPath(a.log);

    if (a.quiet)
    {
        // тихий режим (тесты/автоматизация): без окна, код возврата 0/1
        HANDLE hOut0 = GetStdHandle(STD_OUTPUT_HANDLE);
        bool haveOut = (hOut0 != nullptr && hOut0 != INVALID_HANDLE_VALUE);
        if (!haveOut && AttachConsole(ATTACH_PARENT_PROCESS))
        {
            FILE* f = nullptr;
            freopen_s(&f, "CONOUT$", "w", stdout);
            freopen_s(&f, "CONOUT$", "w", stderr);
            SetConsoleOutputCP(CP_UTF8);
        }
        g_logStarted = false;
        std::wstring payload = a.payload.empty() ? JoinPath(g_exeDir, L"payload") : CleanPath(a.payload);
        Reporter rep;
        rep.status = [](const std::wstring&) {};
        rep.progress = [](int, int) {};
        WorkerResult r;
        if (a.check)
        {
            UpdateCheck u = DoCheck(a.game);
            if (u.error) { OutLine("CHECK error=" + WideToUtf8(u.err)); return 1; }
            char cb[512];
            snprintf(cb, sizeof(cb), "CHECK available=%d version=%s files=%d bytes=%lld launcher=%d", u.available ? 1 : 0, WideToUtf8(u.version).c_str(), u.files, u.bytes, u.launcherNew ? 1 : 0);
            OutLine(cb);
            return 0;
        }
        if (a.update)
        {
            r = DoUpdate(g_exeDir, a.game, rep);
            if (r.ok) ApplyPendingLauncherUpdate();
        }
        else if (a.online)
        {
            r = DoOnlineInstall(g_exeDir, a.game, rep);
            if (r.ok) ApplyPendingLauncherUpdate();
        }
        else if (a.clean) r = DoClean(g_exeDir, a.game, rep);
        else if (a.uninstall) r = DoUninstall(g_exeDir, a.game, rep);
        else r = DoInstall(g_exeDir, payload, a.game, rep);
        OutLine(r.ok ? "RESULT OK" : "RESULT FAIL");
        OutLine(WideToUtf8(r.title + L"\n" + r.msg));
        return r.ok ? 0 : 1;
    }

    // GUI
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    GdiplusStartupInput gi; ULONG_PTR gtok = 0;
    GdiplusStartup(&gtok, &gi, nullptr);

    UINT dpi = 96;
    {
        HDC sdc = GetDC(nullptr);
        if (sdc) { dpi = (UINT)GetDeviceCaps(sdc, LOGPIXELSX); ReleaseDC(nullptr, sdc); }
    }
    if (dpi == 0) dpi = 96;
    g_scale = (float)dpi / 96.0f;

    {
        HICON hi = (HICON)LoadImageW(hInst, MAKEINTRESOURCEW(1), IMAGE_ICON, 256, 256, LR_DEFAULTCOLOR);
        if (hi) { g_iconBmp = Bitmap::FromHICON(hi); DestroyIcon(hi); }
    }

    g_gameDir = FindPalworld(a.game);
    if (a.update) g_autoOp = OP_UPDATE;
    else if (a.online) g_autoOp = OP_ONLINE;
    else if (a.clean) g_autoOp = OP_CLEAN;
    else if (a.uninstall) g_autoOp = OP_UNINSTALL;
    else g_autoOp = OP_INSTALL;
    if ((a.install || a.uninstall || a.clean || a.update || a.online) && !g_gameDir.empty()) g_autoStart = true;
    Log(std::wstring(L"PWE_Setup v") + kAppVersion + L" запущен. Репозиторий обновлений: " + g_repoBase);
    if (g_gameDir.empty()) Log(L"Palworld не найден автоматически — выбери папку игры кнопкой «Обзор…».");
    else Log(L"Папка игры: " + g_gameDir);
    Log(L"Закрой игру и нажми «Установить» (или «Удалить» / «Очистить игру»).");

    WNDCLASSEXW wc{ sizeof(wc) };
    wc.style = CS_HREDRAW | CS_VREDRAW;
    wc.lpfnWndProc = WndProc;
    wc.hInstance = hInst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = nullptr;
    wc.lpszClassName = kClassName;
    wc.hIcon = (HICON)LoadImageW(hInst, MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), 0);
    wc.hIconSm = (HICON)LoadImageW(hInst, MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), 0);
    RegisterClassExW(&wc);

    int W = (int)((CW + 2 * SHADOW) * g_scale), H = (int)((CH + 2 * SHADOW) * g_scale);
    int sx = (GetSystemMetrics(SM_CXSCREEN) - W) / 2, sy = (GetSystemMetrics(SM_CYSCREEN) - H) / 2;
    HWND hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_APPWINDOW, kClassName, L"Palworld Extended — установка модпака", WS_POPUP, sx, sy, W, H, nullptr, nullptr, hInst, nullptr);
    if (!hwnd) return 1;
    PaintWindow(hwnd);
    ShowWindow(hwnd, SW_SHOW);
    UpdateWindow(hwnd);

    DeleteFileW(LPth(ExePath() + L".old").c_str());
    if (g_autoStart)
    {
        // запуск от администратора после UAC: сразу начинаем операцию
        PostMessageW(hwnd, WM_APP + 3, 0, 0);
    }
    else StartCheck();

    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0))
    {
        if (msg.message == WM_APP + 3)
        {
            StartWorker(g_autoOp, true);
            continue;
        }
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    if (g_worker.joinable()) g_worker.join();
    if (g_checkThread.joinable()) g_checkThread.join();
    ApplyPendingLauncherUpdate();
    if (g_iconBmp) { delete g_iconBmp; g_iconBmp = nullptr; }
    GdiplusShutdown(gtok);
    CoUninitialize();
    return 0;
}
