// PWE_Setup v2 - графический установщик/удалятор/чистильщик клиентского модпака Palworld Reborn (Aurora).
// Окно на Win32 + GDI+ (слоёное, с прозрачностью и скруглением), без консоли. Вся логика (копирование, бэкап,
// манифест, длинные пути >260, очистка папки игры до ванильного состояния) - внутри.
// Тихий режим для тестов: PWE_Setup.exe /install|/online|/update|/uninstall|/clean|/check /game "путь" [/payload "путь"] [/repo "url"] [/log "файл"] /quiet
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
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
#include <condition_variable>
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
static bool g_pendingLauncherUpdate=false;
static std::string stagedLauncherHash;
static std::wstring stagedGame;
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
    if (h && h != INVALID_HANDLE_VALUE && h != reinterpret_cast<HANDLE>(UINT_PTR(0xffffffffu)))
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
// Папка bridge — канал связи Lua-мода и оверлея Aurora (state.json, cmd.txt, overlay.txt, net.txt...).
// На чистой установке её никто не создавал: оверлей молча не мог записать overlay.txt/palboxui.log,
// Lua не мог писать state.json/net.txt, и F10 открывал резервное синее меню вместо Aurora.
static void EnsureBridgeDir(const std::wstring& gameDir)
{
    std::wstring br = JoinPath(gameDir, L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\PalworldExtended\\bridge");
    if (DirCreate(br)) Log(L"Папка bridge готова: " + br);
    else Log(L"Не удалось создать папку bridge: " + br);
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
struct WorkerResult { bool ok = false, cancelled = false; std::wstring title, msg; };

struct KeyFile { const wchar_t* rel; long long size; };
static const KeyFile kKeyFiles[] = {
    { L"Pal\\Binaries\\Win64\\dwmapi.dll", 279552 },
    { L"Pal\\Binaries\\Win64\\ue4ss\\UE4SS.dll", 20713984 },
    // main.dll пересобирается вместе с оверлеем и меняет размер — проверяем только наличие файла
    { L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\PalboxUI\\dlls\\main.dll", 0 },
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

static bool Sha256File(const std::wstring& path, std::string& hexOut);
static std::wstring StagedLauncherPath()
{
    return ExePath()+L"."+std::to_wstring(GetCurrentProcessId())+L".new";
}
static bool ApplyPendingLauncherUpdate(bool restart)
{
    if(!g_pendingLauncherUpdate)return true;
    g_pendingLauncherUpdate=false;
    const auto exe=ExePath(), staged=StagedLauncherPath();
    auto backup=exe+L".old";
    if(FileExistsL(backup))backup+=L"."+std::to_wstring(GetTickCount64());
    auto fail=[&](const std::wstring& reason){
        Log(reason);
        if(!g_quiet)MessageBoxW(nullptr,reason.c_str(),L"Обновление Palworld Reborn",MB_ICONERROR);
        return false;
    };
    std::string hash;
    if(!Sha256File(staged,hash)||hash!=stagedLauncherHash)
        return fail(L"Новая версия отсутствует или изменилась. Текущий лаунчер сохранён.");
    auto move=[](const std::wstring& src,const std::wstring& dst){
        return MoveFileExW(LPth(src).c_str(),LPth(dst).c_str(),MOVEFILE_WRITE_THROUGH)!=FALSE;
    };
    if(!move(exe,backup))return fail(L"Не удалось сохранить предыдущую версию. Обновление остановлено.");
    auto rollback=[&](){
        if(move(backup,exe))return fail(L"Не удалось применить обновление. Предыдущая версия восстановлена.");
        return fail(L"Автоматический откат не удался. Предыдущая версия сохранена в файле:\n"+backup);
    };
    if(!move(staged,exe))return rollback();
    if(restart){
        std::wstring args;
        if(!stagedGame.empty())args=L"/autoupdate /game \""+stagedGame+L"\"";
        auto result=ShellExecuteW(nullptr,L"open",exe.c_str(),args.empty()?nullptr:args.c_str(),g_exeDir.c_str(),SW_SHOWNORMAL);
        if(reinterpret_cast<INT_PTR>(result)<=32){
            if(!move(exe,staged))return fail(L"Запуск не удался. Предыдущая версия сохранена в файле:\n"+backup);
            return rollback();
        }
    }
    return true;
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
// Preserve the previous installation record if a write or replacement fails.
static bool WriteInstallRecord(const std::wstring& path,const std::string& bytes)
{
    auto tmp=path+L"."+std::to_wstring(GetCurrentProcessId())+L".tmp";
    if(WriteAllBytes(tmp,bytes) && MoveFileExW(LPth(tmp).c_str(),LPth(path).c_str(),
        MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH))return true;
    DeleteFileW(LPth(tmp).c_str());
    return false;
}
static WorkerResult RecordFailure()
{
    Log(L"Ошибка записи данных установленной сборки.");
    return {false,false,L"Не удалось сохранить данные установки",
        L"Файлы могли быть скопированы. Проверьте свободное место и права записи в папке игры, затем повторите операцию."};
}
static bool SaveManifest(const std::wstring& manifestPath, const std::set<std::wstring>& s)
{
    std::vector<std::wstring> v(s.begin(), s.end());
    std::sort(v.begin(), v.end(), [](const std::wstring& a, const std::wstring& b) { return _wcsicmp(a.c_str(), b.c_str()) < 0; });
    std::string out = "\xEF\xBB\xBF";
    for (auto& l : v) out += WideToUtf8(l) + "\r\n";
    return WriteInstallRecord(manifestPath, out);
}

// ------------------------------------------------------------------ сеть, SHA-256, манифест обновлений
#ifndef PWE_DEFAULT_REPO
#define PWE_DEFAULT_REPO L"https://raw.githubusercontent.com/OWNER/PalworldExtended/main/"
#endif
static const wchar_t* kAppVersion = L"2.3.11";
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

// ---- скорость потоков: каждый активный поток публикует свою скорость (КБ/с),
// чтобы показывать общую скорость загрузки.
static std::atomic<long long> g_streamSpeed[32] = {};
static std::atomic<int> g_streamsNow{ 16 };

// ---- управление ходом операции: 0 — работаем, 1 — пауза, 2 — отмена
static std::atomic<int> g_runMode{ 0 };
static std::mutex g_runMx;
static std::condition_variable g_runCv;
static std::atomic<unsigned> g_pauseEpoch{ 0 };
static bool RunCancelled() { return g_runMode.load() == 2; }
static bool RunPaused() { return g_runMode.load() == 1; }
static void SetRunMode(int m)
{
    int prev = g_runMode.exchange(m);
    if ((prev == 1) != (m == 1)) g_pauseEpoch.fetch_add(1);
    g_runCv.notify_all();
}
// ждёт, пока пауза не снята; false — если операцию отменили
static bool WaitWhilePaused()
{
    if (g_runMode.load() == 2) return false;
    if (g_runMode.load() != 1) return true;
    std::unique_lock<std::mutex> lk(g_runMx);
    g_runCv.wait(lk, [] { return g_runMode.load() != 1; });
    return g_runMode.load() != 2;
}

#include "preferences.h"
// HTTP GET (WinHTTP): редиректы, таймауты, потоковая отдача через sink
static bool transientFailure(const W& err){
    return err==L"HTTP 408"||err==L"HTTP 429"||err==L"HTTP 500"||err==L"HTTP 502"||
           err==L"HTTP 503"||err==L"HTTP 504"||err==L"обрыв соединения"||
           err==L"сеть недоступна (12002)"||err==L"сеть недоступна (12007)"||
           err==L"сеть недоступна (12029)"||err==L"сеть недоступна (12030)"||
           err==L"сеть недоступна (12032)";
}
static bool HttpGetTo(const std::wstring& urlIn, std::wstring& err, const std::function<bool(const char*, size_t)>& sink,
                      long long* outTotal = nullptr, const std::function<void(long long, long long)>& prog = nullptr, int timeoutMs = 20000,
                      const std::function<bool(long long, long long)>& watchdog = nullptr)
{
    HINTERNET hSession = WinHttpOpen(L"PWE_Setup/2.2", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) hSession = WinHttpOpen(L"PWE_Setup/2.2", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) { err = L"WinHttpOpen: " + std::to_wstring(GetLastError()); return false; }
    WinHttpSetTimeouts(hSession, timeoutMs, timeoutMs, timeoutMs, timeoutMs);
    std::wstring url = urlIn;
    bool ok = false;
    for (int hop = 0; hop < 6; hop++)
    {
        if (!WaitWhilePaused()) { err = L"__cancelled"; break; }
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
            if (!WaitWhilePaused()) { err = L"__cancelled"; break; }
            DWORD rd = 0;
            if (!WinHttpReadData(hReq, buf.data(), (DWORD)buf.size(), &rd)) { err = L"обрыв соединения"; break; }
            if (rd == 0) { ok = total <= 0 || got == total; if(!ok)err=L"обрыв соединения"; break; }
            if (prog && !pace(rd)) {err=L"__cancelled";break;}
            if(prog)transferred+=rd;
            if (!sink(buf.data(), rd)) { err = L"ошибка записи на диск"; break; }
            got += rd;
            if (prog) prog(got, total);
            if (watchdog && !watchdog(got, total)) { err = L"__cancelled"; break; }
        }
        WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
        break;
    }
    WinHttpCloseHandle(hSession);
    return ok;
}

static bool HttpGetString(const std::wstring& url, std::string& out, std::wstring& err, int timeoutMs = 10000)
{
    for (int attempt = 0; attempt <= retryCount.load(); ++attempt)
    {
        out.clear();
        if (HttpGetTo(url, err, [&](const char* d, size_t n) { if (out.size() + n > (8u << 20)) return false; out.append(d, n); return true; }, nullptr, nullptr, timeoutMs)) return true;
        if (!transientFailure(err))break;
        if (attempt < retryCount.load()) { Log(L"Повтор запроса manifest (" + std::to_wstring(attempt + 1) + L"/"+std::to_wstring(retryCount.load())+L"): " + err); Sleep(300); }
    }
    return false;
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

// Конфигурация игрока (PWE_config.lua / PWE_settings.lua): лаунчер только создаёт файл, если его нет, и НИКОГДА не
// перезаписывает существующий — иначе каждое обновление сбрасывает настройки мини-карты, масштаба и прочего.
static bool IsUserConfigPath(const std::wstring& rel)
{
    std::wstring k = NormKey(rel);
    return k == L"pal/binaries/win64/ue4ss/mods/pwe_config.lua" || k == L"pal/binaries/win64/ue4ss/mods/pwe_settings.lua";
}

// qol.lua toggles this blueprint by renaming it. Keep the manifest and URL canonical.
static std::wstring InstalledPath(const std::wstring& game, const std::wstring& rel)
{
    auto path = JoinPath(game, rel);
    if (NormKey(rel) == L"pal/binaries/win64/ue4ss/mods/palschema/mods/palworldextended_content/blueprints/pwe_basex2.json"
        && !FileExistsL(path) && FileExistsL(path + L".off"))
        return path + L".off";
    return path;
}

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
    return WriteInstallRecord(StatePath(gameDir), out);
}

struct UpdatePlan
{
    std::vector<Ent> coreDl, pakDl;
    std::vector<std::wstring> removePaths;
    bool launcherNew = false;
    long long bytes = 0;
    int filesToDownload = 0;
};

static UpdatePlan BuildPlan(const RemoteManifest& man, const LocalState& st, const std::wstring& gameDir, const std::atomic<bool>* stop=nullptr, bool verifyDisk=false)
{
    UpdatePlan p;
    auto KeyOf = [](std::wstring q) { return NormKey(q); };
    std::map<std::wstring, Ent> stCore, stPak, manCore;
    for (auto& e : st.core) stCore[KeyOf(e.path)] = e;
    for (auto& e : st.paks) stPak[KeyOf(e.path)] = e;
    for (auto& e : man.core) manCore[KeyOf(e.path)] = e;
    for (auto& e : man.core)
    {
        if((stop && stop->load())||(verifyDisk&&RunCancelled()))return {};
        std::wstring low = KeyOf(e.path);
        auto it = stCore.find(low);
        std::wstring full = InstalledPath(gameDir, e.path);
        if (IsUserConfigPath(e.path) && FileExistsL(full)) continue;   // конфиг игрока: не трогаем, даже если отличается от манифеста
        if(verifyDisk && !e.sha.empty()){
            std::string hash;
            if(!Sha256File(full,hash)||_stricmp(hash.c_str(),e.sha.c_str())!=0)p.coreDl.push_back(e);
            continue;
        }
        if (it != stCore.end() && !it->second.sha.empty() && it->second.sha == e.sha)
        {
            // состояние совпадает, но файл на диске могли удалить или подменить старым
            // (например, распаковали старый офлайн-архив поверх) — сверяем размер на диске
            if (FileExistsL(full) && FileSizeL(full) == e.size) continue;
            p.coreDl.push_back(e);
            continue;
        }
        if (it == stCore.end() || it->second.sha.empty())
        {
            // локальный файл без известного хэша: считаем sha256 и сверяем
            if (FileExistsL(full) && FileSizeL(full) == e.size)
            {
                std::string h;
                if (Sha256File(full, h) && h == e.sha) continue;
            }
        }
        p.coreDl.push_back(e);
    }
    for (auto& e : st.core) if (!manCore.count(KeyOf(e.path)) && !IsUserConfigPath(e.path)) p.removePaths.push_back(e.path);

    bool paksSame = st.valid && !st.paksVersion.empty() && st.paksVersion == man.paksVersion && st.paks.size() == man.paks.size();
    if (!paksSame || verifyDisk)
    {
        for (auto& e : man.paks)
        {
            if((stop && stop->load())||(verifyDisk&&RunCancelled()))return {};
            if(verifyDisk && !e.sha.empty()){
                std::string hash;
                if(!Sha256File(JoinPath(gameDir,e.path),hash)||_stricmp(hash.c_str(),e.sha.c_str())!=0)p.pakDl.push_back(e);
                continue;
            }
            auto it = stPak.find(KeyOf(e.path));
            if (it != stPak.end() && !e.sha.empty() && it->second.sha == e.sha) continue;
            std::wstring full = InstalledPath(gameDir, e.path);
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

static bool DownloadToFile(const std::wstring& url, const std::wstring& dst, const std::wstring& what, Reporter& rep, long long baseBytes, long long totalBytes, std::wstring& err, const std::function<void(long long, long long)>& onProg = nullptr, int sidHint = -1)
{
    // каждому активному потоку — свой слот скорости; сумма скоростей всех потоков = общая скорость загрузки
    static std::atomic<int> s_streamSeq{ 0 };
    const int sid = (sidHint >= 0) ? (sidHint % 32) : (int)(s_streamSeq.fetch_add(1) % 32);
    int netRetry = 0;
    bool ok = false;
    for (;;)
    {
        err.clear();
        DirCreate(ParentDir(dst));
        DeleteFileW(LPth(dst).c_str());
        HANDLE h = CreateFileW(LPth(dst).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (h == INVALID_HANDLE_VALUE) { err = L"не удалось создать файл на диске"; break; }
        ULONGLONG lastTick = 0, tSample = 0;
        unsigned myEpoch = g_pauseEpoch.load();
        long long gotNow = 0;
        struct Pt { ULONGLONG t; long long got; };
        Pt ring[8]; int ringN = 0, ringHead = 0;
        auto curSpeed = [&]() -> long long
        {
            if (ringN == 0) return 0;
            int oldest = (ringHead - ringN + 8) % 8;
            ULONGLONG dt = GetTickCount64() - ring[oldest].t;
            if (dt < 300) return 0;
            return (gotNow - ring[oldest].got) / (long long)dt;   // байт/мс == КБ/с
        };
        auto prog = [&](long long got, long long total)
        {
            gotNow = got;
            ULONGLONG now = GetTickCount64();
            if (now - lastTick < 90 && got != total) return;
            lastTick = now;
            if (onProg) onProg(got, total > 0 ? total : 0);
            else if (totalBytes > 0) rep.progress((int)((baseBytes + got) / 1024), (int)(totalBytes / 1024));
            wchar_t b[400];
            swprintf_s(b, L"Скачиваю: %s  (%s / %s)", what.c_str(), FmtSize(got).c_str(), FmtSize(total > 0 ? total : 0).c_str());
            rep.status(b);
        };
        // Обновляем скорость потока каждые 400 мс.

        auto watchdog = [&](long long got, long long total) -> bool
        {
            if (RunCancelled()) { err = L"__cancelled"; return false; }
            gotNow = got;
            ULONGLONG now = GetTickCount64();
            unsigned ep = g_pauseEpoch.load();
            if (ep != myEpoch)
            {
                // после паузы скорость считаем заново, чтобы простой не приняли за медленное соединение
                myEpoch = ep; ringN = 0; ringHead = 0; tSample = now;
                return true;
            }
            if (now - tSample < 400) return true;
            tSample = now;
            ring[ringHead].t = now; ring[ringHead].got = got;
            ringHead = (ringHead + 1) % 8; if (ringN < 8) ringN++;
            long long sp = curSpeed();
            g_streamSpeed[sid].store(sp);
            // Повторяем запрос только при временной ошибке WinHTTP или HTTP.
            return true;
        };
        ok = HttpGetTo(url, err, [&](const char* d, size_t n) { DWORD wr = 0; return WriteFile(h, d, (DWORD)n, &wr, nullptr) && wr == n; }, nullptr, prog, 20000, watchdog);
        CloseHandle(h);
        g_streamSpeed[sid].store(0);
        if (ok) break;
        DeleteFileW(LPth(dst).c_str());
        if (err == L"__cancelled") break;                    // отмена — выходим без повторов
        if(netRetry<retryCount.load()&&transientFailure(err)){++netRetry;Sleep(250);continue;}
        break;
    }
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

// распаковка zlib-потока (сжатый пак .zz) в файл dst; usize - ожидаемый размер распакованного пака.
// Потоковая: на входе/выходе буферы по 256 КБ / 1 МБ, поэтому несколько паков можно распаковывать параллельно без сотен МБ RAM.
static bool InflateToFile(const std::wstring& srcZz, const std::wstring& dst, long long usize, std::wstring& err)
{
    if (usize <= 0 || usize > (2LL << 30)) { err = L"неверный размер распакованного файла"; return false; }
    HANDLE hin = CreateFileW(LPth(srcZz).c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (hin == INVALID_HANDLE_VALUE) { err = L"не удалось прочитать сжатый файл"; return false; }
    HANDLE hout = CreateFileW(LPth(dst).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (hout == INVALID_HANDLE_VALUE) { CloseHandle(hin); err = L"не удалось создать файл на диске"; return false; }
    mz_stream st{};
    int zrc = mz_inflateInit(&st);
    bool ok = true, done = false;
    std::wstring ierr;
    if (zrc != MZ_OK) { ok = false; ierr = L"ошибка распаковки (" + std::to_wstring(zrc) + L")"; }
    std::vector<unsigned char> inbuf(256 * 1024), outbuf(1024 * 1024);
    long long written = 0;
    while (ok && !done)
    {
        if (RunCancelled()) { ok = false; ierr = L"__cancelled"; break; }
        DWORD rd = 0;
        if (!ReadFile(hin, inbuf.data(), (DWORD)inbuf.size(), &rd, nullptr)) { ok = false; ierr = L"ошибка чтения сжатого файла"; break; }
        st.next_in = inbuf.data(); st.avail_in = rd;
        int flush = (rd == 0) ? MZ_FINISH : MZ_NO_FLUSH;
        for (;;)
        {
            st.next_out = outbuf.data(); st.avail_out = (unsigned)outbuf.size();
            int rc = mz_inflate(&st, flush);
            size_t have = outbuf.size() - st.avail_out;
            if (have)
            {
                DWORD wr = 0;
                if (!WriteFile(hout, outbuf.data(), (DWORD)have, &wr, nullptr) || wr != have) { ok = false; ierr = L"ошибка записи на диск"; break; }
                written += (long long)have;
                if (written > usize) { ok = false; ierr = L"распакованный файл больше ожидаемого"; break; }
            }
            if (rc == MZ_STREAM_END) { done = true; break; }
            if (rc == MZ_OK)
            {
                if (st.avail_out == 0 || st.avail_in > 0) continue;   // ещё есть данные на входе или место на выходе — жмём дальше
                break;                                                 // вход съеден, нужен следующий кусок
            }
            if (rc == MZ_BUF_ERROR)
            {
                if (st.avail_out == 0) continue;
                if (flush == MZ_FINISH) { ok = false; ierr = L"поток zlib оборван"; }
                break;
            }
            ok = false; ierr = L"ошибка распаковки (" + std::to_wstring(rc) + L")"; break;
        }
        if (ok && rd == 0 && !done) { ok = false; ierr = L"поток zlib оборван"; }
    }
    if (zrc == MZ_OK) mz_inflateEnd(&st);
    CloseHandle(hin); CloseHandle(hout);
    if (ok && (!done || written != usize)) { ok = false; ierr = L"размер распакованного файла не совпал"; }
    if (!ok) { DeleteFileW(LPth(dst).c_str()); err = ierr.empty() ? L"ошибка распаковки" : ierr; }
    return ok;
}

static WorkerResult DoUpdate(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep, bool installMode = false, bool withLauncher = false)
{
    WorkerResult r;
    (void)root;
    auto cancelledResult = [&]() -> WorkerResult
    {
        WorkerResult cr;
        cr.cancelled = true;
        cr.title = L"Отменено";
        cr.msg = L"Операция отменена. Скачанные файлы остались на месте — при следующем запуске установка продолжится с места остановки.";
        Log(L"Операция отменена пользователем.");
        rep.status(L"Отменено");
        return cr;
    };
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
    if(!backupPreferences(gameDir)){
        r.title=L"Ошибка резервного копирования";
        r.msg=L"Не удалось создать копию launcher.json. Обновление остановлено.";
        return r;
    }
    Log(L"Папка игры: " + gameDir);
    rep.status(installMode ? L"Скачиваю список файлов с GitHub…" : L"Проверяю обновления на GitHub…");
    rep.progress(0, 0);
    std::string mtext; std::wstring err;
    if (!HttpGetString(g_repoBase + L"manifest.txt", mtext, err))
    {
        if (RunCancelled()) return cancelledResult();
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
    UpdatePlan plan = BuildPlan(man, st, gameDir, nullptr, true);
    if(RunCancelled())return cancelledResult();
    if (!withLauncher && plan.launcherNew)
    {
        // лаунчер теперь обновляется отдельной кнопкой — в план сборки его не включаем
        plan.bytes -= man.launcherSize;
        if (plan.bytes < 0) plan.bytes = 0;
        plan.launcherNew = false;
    }
    long long totalBytes = plan.bytes;
    Log(L"План: скачать ядро " + std::to_wstring(plan.coreDl.size()) + L", паков " + std::to_wstring(plan.pakDl.size()) + L", удалить " + std::to_wstring(plan.removePaths.size()) + L", лаунчер " + (plan.launcherNew ? L"да" : L"нет") + L", объём " + FmtSize(totalBytes));
    // Сначала обновляется сам лаунчер (если есть новая версия), и только потом — файлы сборки:
    // новая версия перезапустится с /autoupdate и сама докачает файлы сборки. Файлы сборки этой (старой) версией не трогаются.
    if (withLauncher && plan.launcherNew && !installMode)
    {
        if (RunningFromTemp())
        {
            Log(L"Лаунчер: пропускаю самообновление (запущен из временной папки)");
        }
        else
        {
            rep.status(L"Скачиваю новую версию лаунчера…");
            std::wstring newExe = StagedLauncherPath();
            std::wstring werr;
            long long ltotal = man.launcherSize > 0 ? man.launcherSize : 0;
            long long llastInfo = 0;
            auto onProgL = [&](long long got, long long t)
            {
                long long tt = t > 0 ? t : ltotal;
                measure(got,tt,tt>0&&got>=tt,1,L"Загрузка лаунчера");
        if (tt > 0) rep.progress((int)(got / 1024), (int)(tt / 1024));
                long long now = (long long)GetTickCount64();
                if (rep.info && now - llastInfo > 120)
                {
                    llastInfo = now;
                    wchar_t b[200];
                    swprintf_s(b, L"Лаунчер v%s  ·  %s из %s", man.launcherVersion.c_str(), FmtSize(got).c_str(), FmtSize(tt).c_str());
                    rep.info(b);
                }
            };
            bool ldl = DownloadToFile(man.launcherUrl, newExe, L"PWE_Setup.exe", rep, 0, 0, werr, onProgL);
            if (RunCancelled()) { DeleteFileW(LPth(newExe).c_str()); return cancelledResult(); }
            if (ldl)
            {
                std::string h;
                if (FileSizeL(newExe)==man.launcherSize && Sha256File(newExe,h) && h==man.launcherSha)
                {
                    stagedLauncherHash=h;
                    stagedGame=CleanPath(gameDirIn);
                    g_pendingLauncherUpdate=true;
                    if (rep.info) rep.info(L"");
                    rep.status(L"Готово!"); rep.progress(1, 1);
                    Log(L"Лаунчер v" + man.launcherVersion + L" скачан (" + FmtSize(man.launcherSize) + L") — обновится первым, файлы сборки докачает уже новая версия.");
                    r.ok = true;
                    r.title = L"Обновляю лаунчер до v" + man.launcherVersion;
                    r.msg = L"Сначала обновляется лаунчер: v" + man.launcherVersion + L" (" + FmtSize(man.launcherSize) + L").\n\nСейчас лаунчер закроется, откроется заново уже новой версии и сам докачает свежие файлы сборки (v" + man.version + L").";
                    return r;
                }
                DeleteFileW(LPth(newExe).c_str());
                Log(L"Лаунчер: sha256 не совпал — файлы сборки обновляю без обновления лаунчера");
            }
            else Log(L"Лаунчер: не скачался (" + werr + L") — файлы сборки обновляю без обновления лаунчера");
        }
        // обновить лаунчер не получилось — не блокируем обновление файлов сборки
        plan.bytes -= man.launcherSize;
        if (plan.bytes < 0) plan.bytes = 0;
        totalBytes = plan.bytes;
        plan.launcherNew = false;
    }
    if (plan.coreDl.empty() && plan.pakDl.empty() && plan.removePaths.empty() && !plan.launcherNew)
    {
        LocalState ns; ns.valid = true; ns.version = man.version; ns.paksVersion = man.paksVersion;
        ns.core = man.core; ns.paks = man.paks;
        if(!SaveState(gameDir, ns))return RecordFailure();
        {
            // самолечение: список установленных файлов для «Удалить» мог потеряться (старые версии/ручное удаление)
            std::wstring instPath = JoinPath(gameDir, L"_PWE_ClientPack_installed.txt");
            std::set<std::wstring> inst;
            for (auto& e : man.core) inst.insert(e.path);
            for (auto& e : man.paks) inst.insert(e.path);
            if (!FileExistsL(instPath)) Log(L"Список установленных файлов отсутствовал — восстановлен (" + std::to_wstring(inst.size()) + L" файлов)");
            if(!SaveManifest(instPath, inst))return RecordFailure();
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
    const int kDlSlots = prefs.threads;
    std::vector<DlSlot> slots(kDlSlots);
    std::mutex dlMx;                 // защищает doneBytes, dlFiles и r между потоками
    std::atomic<long long> lastReportTick{ 0 };
    // Общий прогресс: половина веса — файлы, половина — байты. Полоса двигается ровно и на тысяче мелких файлов ядра, и на больших паках.
    std::atomic<bool> pakStage{false};
    auto reportWork = [&]()
    {
        {
            long long now = (long long)GetTickCount64();
            long long prev = lastReportTick.load();
            if (now - prev < 60) return;                 // не чаще ~16 раз в секунду, чтобы GUI не захлёбывался
            if (!lastReportTick.compare_exchange_strong(prev, now)) return;
        }
        long long db; int df;
        std::unique_lock<std::mutex> snapshot(dlMx);db=doneBytes;df=dlFiles;
        long long inflightBytes = 0;
        double inflightFrac = 0.0;
        for (auto& s : slots)
        {
            long long g = s.got.load(), t = s.total.load();
            inflightBytes += g;
            if (t > 0) inflightFrac += (double)g / (double)t;
        }
        snapshot.unlock();
        measure(db+inflightBytes,totalBytes,df,totalFiles,pakStage?L"Загрузка паков":L"Загрузка ядра");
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
            long long spKB = 0;
            for (auto& s : g_streamSpeed) spKB += s.load();
            wchar_t ib[256];
            if (spKB > 0) swprintf_s(ib, L"%d из %d  ·  %s из %s  ·  %d%%  ·  %s/с", df, totalFiles, FmtSize(db + inflightBytes).c_str(), FmtSize(totalBytes).c_str(), (int)(f * 100.0 + 0.5), FmtSize(spKB * 1024).c_str());
            else swprintf_s(ib, L"%d из %d  ·  %s из %s  ·  %d%%", df, totalFiles, FmtSize(db + inflightBytes).c_str(), FmtSize(totalBytes).c_str(), (int)(f * 100.0 + 0.5));
            rep.info(ib);
        }
    };
    reportWork();
    auto applyOne = [&](const Ent& e, const std::wstring& url, const wchar_t* kind, int slot = 0, Reporter* repOpt = nullptr) -> bool
    {
        std::wstring dst = InstalledPath(gameDir, e.path);
        if (IsUserConfigPath(e.path) && FileExistsL(dst))
        {
            Log(L"Конфиг игрока сохранён (не перезаписываю): " + e.path);
            return true;
        }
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
        if (!DownloadToFile(url, tmp, what, rp, 0, 0, werr, onProg, slot))
        {
            if (werr == L"__cancelled") { slots[slot].got = 0; slots[slot].total = 0; return false; }
            return fail(L"Ошибка загрузки",
                L"Не удалось скачать:\n" + e.path + L"\n(" + werr + L")\n\nПроверь интернет и нажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.",
                L"ОШИБКА загрузки: " + e.path + L": " + werr);
        }
        if (RunCancelled()) { DeleteFileW(LPth(tmp).c_str()); slots[slot].got = 0; slots[slot].total = 0; return false; }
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
            slots[slot].got=0;slots[slot].total=0;
            doneBytes += e.size;
            dlFiles++;
        }
        slots[slot].got = 0; slots[slot].total = 0;
        reportWork();
        Log((std::wstring(kind) + L": " + e.path));
        return true;
    };
    // сжатый пак: скачать .zz с GitHub Release, распаковать (zlib/miniz), проверить sha256 распакованного
    auto applyPacked = [&](const Ent& e, const wchar_t* kind, int slot, Reporter& rp) -> bool
    {
        std::wstring dst = InstalledPath(gameDir, e.path);
        std::wstring tmp = dst + L".pwe_tmp";
        std::wstring zz = tmp + L".zz";
        std::wstring what = e.path.substr(e.path.find_last_of(L"\\/") + 1);
        std::wstring werr;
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
        if (!DownloadToFile(e.curl, zz, what, rp, 0, 0, werr, [&](long long got, long long total) { slots[slot].got = got; slots[slot].total = total > 0 ? total : 0; reportWork(); }, slot))
        {
            if (werr == L"__cancelled") { slots[slot].got = 0; slots[slot].total = 0; return false; }
            return fail(L"Ошибка загрузки",
                L"Не удалось скачать:\n" + e.path + L"\n(" + werr + L")\n\nПроверь интернет и нажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.",
                L"ОШИБКА загрузки: " + e.path + L": " + werr);
        }
        {
            std::lock_guard<std::mutex> lk(dlMx);
            slots[slot].got=0;slots[slot].total=0;
            doneBytes += e.csize;
        }
        if (RunCancelled()) { DeleteFileW(LPth(zz).c_str()); slots[slot].got = 0; slots[slot].total = 0; return false; }
        slots[slot].got = 0; slots[slot].total = 0;
        reportWork();
        rp.status(L"Распаковываю: " + what);
        std::wstring ierr;
        if (!InflateToFile(zz, tmp, e.usize, ierr))
        {
            DeleteFileW(LPth(zz).c_str());
            if (ierr == L"__cancelled") { slots[slot].got = 0; slots[slot].total = 0; return false; }
            return fail(L"Ошибка распаковки",
                L"Не удалось распаковать файл:\n" + e.path + L"\n(" + ierr + L")\n\nНажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз.",
                L"ОШИБКА распаковки: " + e.path + L": " + ierr);
        }
        DeleteFileW(LPth(zz).c_str());
        if (RunCancelled()) { DeleteFileW(LPth(tmp).c_str()); slots[slot].got = 0; slots[slot].total = 0; return false; }
        std::string h;
        if (!Sha256File(tmp, h) || h != e.sha)
        {
            DeleteFileW(LPth(tmp).c_str());
            return fail(L"Файл повреждён",
                L"Контрольная сумма не совпала после распаковки:\n" + e.path + L"\n\nНажми " + (installMode ? L"«Установить»" : L"«Обновить»") + L" ещё раз (возможно, сеть обрывает загрузку).",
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
            dlFiles++;
        }
        slots[slot].got = 0; slots[slot].total = 0;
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
        g_streamsNow.store(nThreads);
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
                    if (failed.load() || RunCancelled()) break;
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
        if (RunCancelled()) return cancelledResult();
        if (failed.load()) return r;
    }
    // 2) паки (только изменённые): сжатые с GitHub Release (cz=) или обычные — пул потоков,
    //    как в браузере: несколько соединений параллельно, иначе один поток упирается в скорость одного узла CDN.
    if (!plan.pakDl.empty())
    {
        pakStage=true;
        const int kPakThreads = prefs.threads;
        int nThreads = (std::min)(kPakThreads, (int)plan.pakDl.size());
        if (nThreads < 1) nThreads = 1;
        g_streamsNow.store(nThreads);
        std::atomic<size_t> nextIdx{ 0 };
        std::atomic<bool> failed{ false };
        std::atomic<long long> lastStatusTick{ 0 };
        std::vector<std::thread> pool;
        pool.reserve((size_t)nThreads);
        for (int t = 0; t < nThreads; ++t)
        {
            pool.emplace_back([&, t]()
            {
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
                    if (failed.load() || RunCancelled()) break;
                    size_t i = nextIdx.fetch_add(1);
                    if (i >= plan.pakDl.size()) break;
                    const Ent& e = plan.pakDl[i];
                    bool ok;
                    if (!e.curl.empty() && e.csize > 0 && e.usize > 0) ok = applyPacked(e, installMode ? L"Установлен пак" : L"Обновлён пак", t, wrep);
                    else ok = applyOne(e, e.url, installMode ? L"Установлен пак" : L"Обновлён пак", t, &wrep);
                    if (!ok) { failed.store(true); break; }
                }
            });
        }
        for (auto& th : pool) th.join();
        if (RunCancelled()) return cancelledResult();
        if (failed.load()) return r;
    }
    if (RunCancelled()) return cancelledResult();
    measure(doneBytes,totalBytes,dlFiles,totalFiles,L"Завершение установки");
    rep.progress(1000, 1000);
    if (rep.info) rep.info(L"");
    // 3) устаревшие файлы
    for (auto& rel : plan.removePaths)
    {
        std::wstring full = InstalledPath(gameDir, rel);
        if (FileExistsL(full) && DeleteFileW(LPth(full).c_str())) Log(L"Удалён устаревший файл: " + rel);
    }
    EnsureBridgeDir(gameDir);
    // 4) состояние + список файлов для «Удалить»
    LocalState ns; ns.valid = true; ns.version = man.version; ns.paksVersion = man.paksVersion;
    ns.core = man.core; ns.paks = man.paks;
    if(!SaveState(gameDir, ns))return RecordFailure();
    {
        std::set<std::wstring> inst;
        for (auto& e : man.core) inst.insert(e.path);
        for (auto& e : man.paks) inst.insert(e.path);
        if(!SaveManifest(JoinPath(gameDir, L"_PWE_ClientPack_installed.txt"), inst))return RecordFailure();
    }
    if (RunCancelled()) return cancelledResult();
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
    return r;
}

static WorkerResult DoOnlineInstall(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep)
{
    return DoUpdate(root, gameDirIn, rep, true);
}

// обновление только лаунчера: скачивает PWE_Setup.exe.new с GitHub Release и подменяет exe при выходе
static WorkerResult DoLauncherUpdate(const std::wstring& root, const std::wstring& gameDirIn, Reporter& rep)
{
    if(!backupPreferences()){
        WorkerResult error;
        error.title=L"Ошибка резервного копирования";
        error.msg=L"Не удалось создать копию launcher.json.";
        return error;
    }
    WorkerResult r;
    (void)root;
    auto cancelledResult = [&]() -> WorkerResult
    {
        WorkerResult cr;
        cr.cancelled = true;
        cr.title = L"Отменено";
        cr.msg = L"Обновление лаунчера отменено.";
        Log(L"Обновление лаунчера отменено пользователем.");
        rep.status(L"Отменено");
        return cr;
    };
    Log(L"Запуск обновления лаунчера. Текущая версия: " + std::wstring(kAppVersion) + L". Лог: " + g_logPath);
    rep.status(L"Проверяю версию лаунчера на GitHub…");
    rep.progress(0, 0);
    std::string mtext; std::wstring err;
    if (!HttpGetString(g_repoBase + L"manifest.txt", mtext, err))
    {
        if (RunCancelled()) return cancelledResult();
        r.title = L"GitHub недоступен";
        r.msg = L"Не удалось получить manifest.txt с GitHub:\n" + err + L"\n\nПроверь интернет и повтори позже.";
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
    if (man.launcherVersion.empty() || CmpVer(man.launcherVersion, kAppVersion) <= 0 || man.launcherUrl.empty())
    {
        rep.status(L"Готово!"); rep.progress(1, 1);
        r.ok = true;
        r.title = L"Лаунчер актуален";
        r.msg = L"Установлена последняя версия лаунчера — v" + std::wstring(kAppVersion) + L".";
        Log(L"Обновление лаунчера не требуется: установлена последняя версия.");
        return r;
    }
    if (RunningFromTemp())
    {
        r.title = L"Лаунчер запущен из временной папки";
        r.msg = L"Похоже, PWE_Setup.exe запущен прямо из архива — самообновление в этом случае не выполняется.\n\nРаспакуй лаунчер в обычную папку и повтори.";
        Log(L"ОШИБКА: лаунчер запущен из временной папки: " + g_exeDir);
        return r;
    }
    std::wstring newExe = StagedLauncherPath();
    long long total = man.launcherSize > 0 ? man.launcherSize : 0;
    rep.status(L"Скачиваю лаунчер v" + man.launcherVersion + L"…");
    long long lastInfo = 0;
    auto onProg = [&](long long got, long long t)
    {
        long long tt = t > 0 ? t : total;
        measure(got,tt,tt>0&&got>=tt,1,L"Загрузка лаунчера");
        if (tt > 0) rep.progress((int)(got / 1024), (int)(tt / 1024));
        long long now = (long long)GetTickCount64();
        if (rep.info && now - lastInfo > 120)
        {
            lastInfo = now;
            wchar_t b[200];
            swprintf_s(b, L"Лаунчер v%s  ·  %s из %s", man.launcherVersion.c_str(), FmtSize(got).c_str(), FmtSize(tt).c_str());
            rep.info(b);
        }
    };
    std::wstring werr;
    if (!DownloadToFile(man.launcherUrl, newExe, L"PWE_Setup.exe", rep, 0, 0, werr, onProg))
    {
        if (werr == L"__cancelled") return cancelledResult();
        r.title = L"Ошибка загрузки лаунчера";
        r.msg = L"Не удалось скачать новую версию лаунчера:\n(" + werr + L")\n\nПроверь интернет и повтори позже.";
        Log(L"ОШИБКА загрузки лаунчера: " + werr);
        return r;
    }
    if (RunCancelled()) { DeleteFileW(LPth(newExe).c_str()); return cancelledResult(); }
    std::string h;
    if (FileSizeL(newExe)!=man.launcherSize || !Sha256File(newExe,h) || h!=man.launcherSha)
    {
        DeleteFileW(LPth(newExe).c_str());
        r.title = L"Файл повреждён";
        r.msg = L"Контрольная сумма лаунчера не совпала.\n\nПопробуй ещё раз позже.";
        Log(L"ОШИБКА sha256 лаунчера: получено " + Utf8ToWide(h));
        return r;
    }
    stagedLauncherHash=h;
    stagedGame=CleanPath(gameDirIn);
    g_pendingLauncherUpdate=true;
    rep.status(L"Готово!"); rep.progress(1, 1);
    if (rep.info) rep.info(L"");
    Log(L"Лаунчер v" + man.launcherVersion + L" скачан (" + FmtSize(man.launcherSize) + L") — подменится при выходе.");
    r.ok = true;
    r.title = L"Подготовлен лаунчер v" + man.launcherVersion;
    r.msg = L"Лаунчер v" + man.launcherVersion + L" скачан (" + FmtSize(man.launcherSize) + L").\n\nСейчас лаунчер закроется, откроется заново уже новой версии и сам докачает свежие файлы сборки (если они есть).";
    return r;
}

static std::atomic<bool> checkStop{false};
struct UpdateCheck
{
    std::wstring localVersion;
    bool done = false, available = false, error = false, launcherNew = false, needGameDir = false;
    std::wstring err, version, notes;
    int files = 0;
    long long bytes = 0;
    int coreCount = 0, pakCount = 0;
    long long totalBytes = 0;
    // раздельные проверки: сборка модов и лаунчер
    bool installed = false;
    bool modAvailable = false;
    int modFiles = 0;
    long long modBytes = 0;
    bool launcherAvailable = false;
    std::wstring launcherVersion;
    long long launcherSize = 0;
};
static UpdateCheck g_upd;
static std::atomic<bool> g_checking{ false };
static std::thread g_checkThread;

static void ReadInstalledForOfflinePlay(UpdateCheck& u, const std::wstring& game)
{
    if (!LooksLikeGameDir(game)) return;
    auto local = LoadState(game);
    if (!local.valid || local.core.empty()) return;
    u.installed = true;
    u.localVersion = u.version = local.version;
}

static UpdateCheck DoCheck(const std::wstring& gameDirIn)
{
    UpdateCheck u;
    ReadInstalledForOfflinePlay(u, CleanPath(gameDirIn));
    std::string mtext; std::wstring err;
    if (!HttpGetString(g_repoBase + L"manifest.txt", mtext, err, 12000)) { u.error = true; u.err = err; return u; }
    if(checkStop.load())return u;
    RemoteManifest man = ParseRemoteManifest(mtext);
    if (!man.valid) { u.error = true; u.err = L"некорректный manifest.txt"; return u; }
    u.version = man.version; u.notes = man.notes;
    u.coreCount = (int)man.core.size();
    u.pakCount = (int)man.paks.size();
    u.totalBytes = 0;
    for (const auto& e : man.core) u.totalBytes += e.size;
    if (!man.paksZ.empty()) { for (const auto& e : man.paksZ) u.totalBytes += e.csize; }
    else { for (const auto& e : man.paks) u.totalBytes += e.size; }
    std::wstring gameDir = CleanPath(gameDirIn);
    if (gameDir.empty() || !LooksLikeGameDir(gameDir)) { u.error = true; u.needGameDir = true; u.err = L"сначала укажи папку игры"; return u; }
    LocalState st = LoadState(gameDir);
    UpdatePlan plan = BuildPlan(man, st, gameDir,&checkStop);
    u.localVersion=st.version;
    u.installed = st.valid;
    u.modFiles = plan.filesToDownload;
    u.modBytes = plan.bytes - (plan.launcherNew ? man.launcherSize : 0);
    if (u.modBytes < 0) u.modBytes = 0;
    u.modAvailable = !(plan.coreDl.empty() && plan.pakDl.empty() && plan.removePaths.empty());
    u.launcherNew = plan.launcherNew;
    u.launcherAvailable = plan.launcherNew;
    u.launcherVersion = man.launcherVersion;
    u.launcherSize = man.launcherSize;
    u.files = plan.filesToDownload;
    u.bytes = plan.bytes;
    u.available = u.modAvailable || u.launcherAvailable;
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
        std::wstring src = InstalledPath(gameDir, rel);
        if (FileExistsL(src))
        {
            std::wstring dst = JoinPath(backupRoot, src.size() > JoinPath(gameDir, rel).size() ? rel + L".off" : rel);
            return DirCreate(ParentDir(dst)) && CopyLong(src,dst);
        }
        return false;
    };

    int total = (int)files.size();
    int copied = 0, backed = 0, lastPct = -1;
    for (int i = 0; i < total; i++)
    {
        if (RunCancelled())
        {
            r.cancelled = true;
            r.title = L"Отменено";
            r.msg = L"Установка отменена. Запусти установку ещё раз — файлы перезапишутся полностью.";
            Log(L"Установка отменена пользователем (скопировано " + std::to_wstring(copied) + L" из " + std::to_wstring(total) + L").");
            rep.status(L"Отменено");
            return r;
        }
        const std::wstring& src = files[i].first;
        const std::wstring& rel = files[i].second;
        std::wstring dst = InstalledPath(gameDir, rel);
        try
        {
            if (IsUserConfigPath(rel) && FileExistsL(dst))
            {
                Log(L"Конфиг игрока сохранён (не перезаписываю): " + rel);   // настройки не сбрасываются при переустановке из архива
            }
            else
            {
                if (!DirCreate(ParentDir(dst))) throw std::runtime_error("не удалось создать папку");
                if (FileExistsL(dst) && !manifest.count(rel)) { if(!backupFile(rel))throw std::runtime_error("не удалось сохранить резервную копию"); backed++; }   // свои же файлы с прошлой установки не бэкапим
                if (!CopyLong(src, dst)) throw std::runtime_error("ошибка копирования");
            }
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
                std::wstring dst = InstalledPath(gameDir, rel);
                DirCreate(ParentDir(dst));
                if (FileExistsL(dst) && !manifest.count(rel) && !backupFile(rel))
                    return {false,false,L"Ошибка резервного копирования",rel};
                if(!CopyLong(f.first, dst))return {false,false,L"Ошибка установки HUD Locator",rel};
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

    if (!SaveManifest(manifestPath, manifest))return RecordFailure();
    // локальное состояние для автообновления (хэши ядра; для паков достаточно размера)
    {
        rep.status(L"Считаю контрольные суммы…");
        LocalState st; st.valid = true; st.version = L""; st.paksVersion = L"";
        for (auto& rel : manifest)
        {
            std::wstring full = InstalledPath(gameDir, rel);
            std::wstring low = Lower(rel);
            Ent e; e.path = rel; for (auto& c : e.path) if (c == L'\\') c = L'/'; e.size = FileSizeL(full); e.sha.clear();
            if (low.rfind(L"pal\\content\\paks\\~mods\\", 0) == 0) st.paks.push_back(e);
            else { Sha256File(full, e.sha); st.core.push_back(e); }
        }
        EnsureBridgeDir(gameDir);
        if(!SaveState(gameDir, st))return RecordFailure();
        Log(L"Состояние для автообновления записано (ядро " + std::to_wstring(st.core.size()) + L", паков " + std::to_wstring(st.paks.size()) + L")");
    }
    // Офлайн-архив мог быть старым (payload с прошлой версией — например, старый оверлей).
    // Сверяемся с GitHub-манифестом и, если архив отстал, докачиваем актуальные файлы.
    {
        std::wstring archVer;
        {
            std::wstring vt = ReadAllTextUtf8(JoinPath(root, L"VERSION.txt"));
            size_t i = 0;
            while (i < vt.size())
            {
                size_t j = vt.find(L'\n', i); if (j == std::wstring::npos) j = vt.size();
                std::wstring l = Trim(vt.substr(i, j - i));
                i = j + 1;
                size_t b = l.find(L"Build date:");
                if (b != std::wstring::npos) { archVer = Trim(l.substr(b + 11)); break; }
            }
        }
        if (!archVer.empty()) Log(L"Архив payload: дата сборки " + archVer);
        rep.status(L"Проверяю актуальность сборки на GitHub…");
        std::string mtext; std::wstring merr;
        bool online = HttpGetString(g_repoBase + L"manifest.txt", mtext, merr, 12000);
        RemoteManifest rman;
        if (online) rman = ParseRemoteManifest(mtext);
        if (online && rman.valid)
        {
            LocalState st = LoadState(gameDir);
            UpdatePlan plan = BuildPlan(rman, st, gameDir);
            Log(L"Сверка с GitHub: в манифесте v" + rman.version + L", докачать ядро " + std::to_wstring(plan.coreDl.size()) + L", паков " + std::to_wstring(plan.pakDl.size()));
            if (!plan.coreDl.empty() || !plan.pakDl.empty())
            {
                Log(L"Архив устарел — докачиваю актуальные файлы с GitHub (v" + rman.version + L")");
                rep.status(L"Архив устарел — обновляю до v" + rman.version + L" с GitHub…");
                WorkerResult ur = DoUpdate(root, gameDir, rep, false, false);
                if (ur.ok)
                {
                    ur.title = L"Готово! Архив был старый — сборка обновлена до v" + rman.version;
                    ur.msg = L"Файлы из архива установлены, а свежие докачаны с GitHub.\n" + ur.msg;
                    return ur;
                }
                if (ur.cancelled) return ur;
                ur.title = L"Архив установлен, но обновиться не удалось";
                ur.msg = L"Модпак из старого архива установлен, но докачать свежие файлы с GitHub не получилось:\n" + ur.msg + L"\n\nПроверь интернет и нажми «Проверить», затем «Обновить».";
                return ur;
            }
            Log(L"Архив актуален: версия v" + rman.version);
        }
        else
        {
            Log(L"GitHub недоступен — проверка актуальности архива пропущена: " + (online ? std::wstring(L"манифест не распознан") : merr));
        }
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
        if(IsUserConfigPath(rel))continue;
        std::wstring p = InstalledPath(gameDir, rel);
        if(FileExistsL(p)){
            if(!DeleteFileW(LPth(p).c_str()))
                return {false,false,L"Удаление не завершено",L"Не удалось удалить файл. Закройте использующие его программы и повторите удаление.\n"+rel};
            removed++;
        }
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
            if(IsUserConfigPath(f.second) && FileExistsL(dst))continue;
            if(!DirCreate(ParentDir(dst)) || !CopyLong(f.first,dst))
                return {false,false,L"Восстановление не завершено",L"Повторите удаление после проверки прав записи.\n"+f.second};
            restored++;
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

static const float CW = 1000.0f;     // логическая ширина контента
static const float CH = 640.0f;      // логическая высота контента
static const float SHADOW = 20.0f;   // поле под тень
static const float SIDEW = 240.0f;   // ширина боковой панели
static const float TOPH = 62.0f;     // высота верхней полосы

static HWND g_hwnd = nullptr;
static HINSTANCE g_hInst = nullptr;
static Bitmap* g_iconBmp = nullptr;
static std::wstring g_gameDir;
static std::wstring g_status = L"Готов к установке";
static std::wstring g_progInfo;
static std::wstring g_lastMsg;
static int g_done = 0, g_total = 0;
static int g_state = 0;           // 0 idle, 1 working, 2 done-ok, 3 error
static int g_page = 0;            // 0 обзор, 1 журнал, 2 о моде
static int g_hover = -1;
static bool g_tracking = false;
static int g_autoOp = 0;          // 0 install, 1 uninstall, 2 clean
static bool g_autoStart = false;
static std::thread g_worker;

static int g_lastOp = 0;
static bool g_closeAfterCancel = false;
enum { BTN_INSTALL = 1, BTN_UNINSTALL = 2, BTN_BROWSE = 3, BTN_EXIT = 4, BTN_CLEAN = 5, BTN_MIN = 6, BTN_CLOSE = 7, BTN_UPDATE = 8,
       BTN_NAV0 = 9, BTN_NAV1 = 10, BTN_NAV2 = 11, BTN_GITHUB = 12, BTN_OPEN = 13, BTN_OPENLOG = 14, BTN_PAUSE = 15, BTN_CANCEL = 16,
       BTN_UPDATE_LAUNCHER = 17, BTN_PLAY = 18 };
enum { OP_INSTALL = 0, OP_UNINSTALL = 1, OP_CLEAN = 2, OP_UPDATE = 3, OP_ONLINE = 4, OP_LAUNCHER = 5 };

// пауза и отмена доступны для операций с загрузкой/копированием файлов
static bool CanControlRun()
{
    return g_state == 1 && (g_lastOp == OP_UPDATE || g_lastOp == OP_ONLINE || g_lastOp == OP_INSTALL || g_lastOp == OP_LAUNCHER);
}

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

static float TextW(Graphics& g, const std::wstring& s, Font& f)
{
    StringFormat sf(StringFormat::GenericTypographic());
    RectF rc; g.MeasureString(s.c_str(), (INT)s.size(), &f, PointF(0, 0), &sf, &rc);
    return rc.Width;
}

static float TrackedWidth(Graphics& g, const std::wstring& s, Font& f, float track)
{
    StringFormat sf(StringFormat::GenericTypographic());
    float w = 0;
    for (size_t i = 0; i < s.size(); i++)
    {
        RectF rc; g.MeasureString(s.c_str() + i, 1, &f, PointF(0, 0), &sf, &rc);
        w += rc.Width;
        if (i + 1 < s.size()) w += track;
    }
    return w;
}

// Текст с разрядкой (для мелких заголовков-«капсов»)
static float DrawTracked(Graphics& g, const std::wstring& s, Font& f, Brush& br, float x, float y, float h, float track, StringAlignment al = StringAlignmentNear)
{
    float w = TrackedWidth(g, s, f, track);
    if (al == StringAlignmentCenter) x -= w * 0.5f;
    else if (al == StringAlignmentFar) x -= w;
    StringFormat sf(StringFormat::GenericTypographic());
    sf.SetFormatFlags(StringFormatFlagsNoWrap);
    float lh = f.GetHeight(&g);
    float ty = y + (h - lh) * 0.5f;
    float cx = x;
    for (size_t i = 0; i < s.size(); i++)
    {
        g.DrawString(s.c_str() + i, 1, &f, PointF(cx, ty), &sf, &br);
        RectF rc; g.MeasureString(s.c_str() + i, 1, &f, PointF(0, 0), &sf, &rc);
        cx += rc.Width + track;
    }
    return w;
}

static std::wstring FirstLine(const std::wstring& s)
{
    size_t p = s.find(L'\n');
    std::wstring r = (p == std::wstring::npos) ? s : s.substr(0, p);
    while (!r.empty() && (r.back() == L'\r' || r.back() == L' ')) r.pop_back();
    return r;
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
static Color Tint(const Color& c, int a)
{
    if (a < 0) a = 0; if (a > 255) a = 255;
    return Color((BYTE)a, c.GetR(), c.GetG(), c.GetB());
}

// ---- векторные значки (рисуются кодом, без растров)
static void IconGrid(Graphics& g, const RectF& b, const Color& c)
{
    SolidBrush br(c);
    float gap = b.Width * 0.14f, s = (b.Width - gap) * 0.5f, rad = s * 0.28f;
    for (int i = 0; i < 2; i++) for (int j = 0; j < 2; j++) FillRound(g, RectF(b.X + j * (s + gap), b.Y + i * (s + gap), s, s), rad, &br);
}
static void IconTerm(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.8f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    GraphicsPath path; RoundRectPath(path, RectF(b.X + b.Width * 0.08f, b.Y + b.Height * 0.16f, b.Width * 0.84f, b.Height * 0.68f), b.Width * 0.2f);
    g.DrawPath(&p, &path);
    g.DrawLine(&p, b.X + b.Width * 0.28f, b.Y + b.Height * 0.40f, b.X + b.Width * 0.44f, b.Y + b.Height * 0.50f);
    g.DrawLine(&p, b.X + b.Width * 0.44f, b.Y + b.Height * 0.50f, b.X + b.Width * 0.28f, b.Y + b.Height * 0.60f);
    g.DrawLine(&p, b.X + b.Width * 0.56f, b.Y + b.Height * 0.62f, b.X + b.Width * 0.72f, b.Y + b.Height * 0.62f);
}
static void IconInfo(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.8f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound);
    g.DrawEllipse(&p, b.X + b.Width * 0.10f, b.Y + b.Height * 0.10f, b.Width * 0.80f, b.Height * 0.80f);
    g.DrawLine(&p, b.X + b.Width * 0.50f, b.Y + b.Height * 0.46f, b.X + b.Width * 0.50f, b.Y + b.Height * 0.68f);
    SolidBrush br(c); float r = b.Width * 0.075f;
    g.FillEllipse(&br, b.X + b.Width * 0.50f - r, b.Y + b.Height * 0.31f - r, r * 2, r * 2);
}
static void IconCode(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.8f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    PointF l[3] = { PointF(b.X + b.Width * 0.38f, b.Y + b.Height * 0.24f), PointF(b.X + b.Width * 0.10f, b.Y + b.Height * 0.50f), PointF(b.X + b.Width * 0.38f, b.Y + b.Height * 0.76f) };
    g.DrawLines(&p, l, 3);
    PointF r[3] = { PointF(b.X + b.Width * 0.62f, b.Y + b.Height * 0.24f), PointF(b.X + b.Width * 0.90f, b.Y + b.Height * 0.50f), PointF(b.X + b.Width * 0.62f, b.Y + b.Height * 0.76f) };
    g.DrawLines(&p, r, 3);
}
static void IconArrowNE(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    g.DrawLine(&p, b.X + b.Width * 0.20f, b.Y + b.Height * 0.80f, b.X + b.Width * 0.80f, b.Y + b.Height * 0.20f);
    g.DrawLine(&p, b.X + b.Width * 0.36f, b.Y + b.Height * 0.20f, b.X + b.Width * 0.80f, b.Y + b.Height * 0.20f);
    g.DrawLine(&p, b.X + b.Width * 0.80f, b.Y + b.Height * 0.20f, b.X + b.Width * 0.80f, b.Y + b.Height * 0.64f);
}
static void IconFolder(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    GraphicsPath body; RoundRectPath(body, RectF(b.X + b.Width * 0.10f, b.Y + b.Height * 0.30f, b.Width * 0.80f, b.Height * 0.52f), b.Width * 0.14f);
    g.DrawPath(&p, &body);
    g.DrawLine(&p, b.X + b.Width * 0.14f, b.Y + b.Height * 0.30f, b.X + b.Width * 0.14f, b.Y + b.Height * 0.22f);
    g.DrawLine(&p, b.X + b.Width * 0.14f, b.Y + b.Height * 0.22f, b.X + b.Width * 0.44f, b.Y + b.Height * 0.22f);
    g.DrawLine(&p, b.X + b.Width * 0.44f, b.Y + b.Height * 0.22f, b.X + b.Width * 0.52f, b.Y + b.Height * 0.30f);
}
static void IconExternal(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    PointF box[8] = { PointF(b.X + b.Width * 0.54f, b.Y + b.Height * 0.14f), PointF(b.X + b.Width * 0.26f, b.Y + b.Height * 0.14f),
                      PointF(b.X + b.Width * 0.14f, b.Y + b.Height * 0.26f), PointF(b.X + b.Width * 0.14f, b.Y + b.Height * 0.74f),
                      PointF(b.X + b.Width * 0.26f, b.Y + b.Height * 0.86f), PointF(b.X + b.Width * 0.74f, b.Y + b.Height * 0.86f),
                      PointF(b.X + b.Width * 0.86f, b.Y + b.Height * 0.74f), PointF(b.X + b.Width * 0.86f, b.Y + b.Height * 0.46f) };
    g.DrawLines(&p, box, 8);
    g.DrawLine(&p, b.X + b.Width * 0.40f, b.Y + b.Height * 0.60f, b.X + b.Width * 0.88f, b.Y + b.Height * 0.12f);
    g.DrawLine(&p, b.X + b.Width * 0.54f, b.Y + b.Height * 0.12f, b.X + b.Width * 0.88f, b.Y + b.Height * 0.12f);
    g.DrawLine(&p, b.X + b.Width * 0.88f, b.Y + b.Height * 0.12f, b.X + b.Width * 0.88f, b.Y + b.Height * 0.46f);
}
static void IconDownload(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(2.0f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    g.DrawEllipse(&p, b.X + b.Width * 0.08f, b.Y + b.Height * 0.08f, b.Width * 0.84f, b.Height * 0.84f);
    g.DrawLine(&p, b.X + b.Width * 0.50f, b.Y + b.Height * 0.30f, b.X + b.Width * 0.50f, b.Y + b.Height * 0.68f);
    g.DrawLine(&p, b.X + b.Width * 0.34f, b.Y + b.Height * 0.52f, b.X + b.Width * 0.50f, b.Y + b.Height * 0.68f);
    g.DrawLine(&p, b.X + b.Width * 0.66f, b.Y + b.Height * 0.52f, b.X + b.Width * 0.50f, b.Y + b.Height * 0.68f);
}
static void IconShield(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    PointF pts[6] = { PointF(b.X + b.Width * 0.50f, b.Y + b.Height * 0.10f), PointF(b.X + b.Width * 0.84f, b.Y + b.Height * 0.24f), PointF(b.X + b.Width * 0.84f, b.Y + b.Height * 0.50f),
                      PointF(b.X + b.Width * 0.50f, b.Y + b.Height * 0.90f), PointF(b.X + b.Width * 0.16f, b.Y + b.Height * 0.50f), PointF(b.X + b.Width * 0.16f, b.Y + b.Height * 0.24f) };
    g.DrawPolygon(&p, pts, 6);
}
static void IconWindow(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound);
    GraphicsPath body; RoundRectPath(body, RectF(b.X + b.Width * 0.10f, b.Y + b.Height * 0.16f, b.Width * 0.80f, b.Height * 0.68f), b.Width * 0.16f);
    g.DrawPath(&p, &body);
    g.DrawLine(&p, b.X + b.Width * 0.10f, b.Y + b.Height * 0.40f, b.X + b.Width * 0.90f, b.Y + b.Height * 0.40f);
    g.DrawLine(&p, b.X + b.Width * 0.28f, b.Y + b.Height * 0.60f, b.X + b.Width * 0.50f, b.Y + b.Height * 0.60f);
}
static void IconTarget(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound);
    float cx = b.X + b.Width * 0.5f, cy = b.Y + b.Height * 0.5f, r = b.Width * 0.34f;
    g.DrawEllipse(&p, cx - r, cy - r, r * 2, r * 2);
    SolidBrush br(c); float r2 = b.Width * 0.11f;
    g.FillEllipse(&br, cx - r2, cy - r2, r2 * 2, r2 * 2);
    g.DrawLine(&p, cx, b.Y + b.Height * 0.08f, cx, b.Y + b.Height * 0.20f);
    g.DrawLine(&p, cx, b.Y + b.Height * 0.80f, cx, b.Y + b.Height * 0.92f);
    g.DrawLine(&p, b.X + b.Width * 0.08f, cy, b.X + b.Width * 0.20f, cy);
    g.DrawLine(&p, b.X + b.Width * 0.80f, cy, b.X + b.Width * 0.92f, cy);
}
static void IconLayers(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.7f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound); p.SetLineJoin(LineJoinRound);
    PointF top[4] = { PointF(b.X + b.Width * 0.50f, b.Y + b.Height * 0.12f), PointF(b.X + b.Width * 0.90f, b.Y + b.Height * 0.34f),
                      PointF(b.X + b.Width * 0.50f, b.Y + b.Height * 0.56f), PointF(b.X + b.Width * 0.10f, b.Y + b.Height * 0.34f) };
    g.DrawPolygon(&p, top, 4);
    PointF l1[3] = { PointF(b.X + b.Width * 0.12f, b.Y + b.Height * 0.52f), PointF(b.X + b.Width * 0.50f, b.Y + b.Height * 0.74f), PointF(b.X + b.Width * 0.88f, b.Y + b.Height * 0.52f) };
    g.DrawLines(&p, l1, 3);
    PointF l2[3] = { PointF(b.X + b.Width * 0.12f, b.Y + b.Height * 0.68f), PointF(b.X + b.Width * 0.50f, b.Y + b.Height * 0.90f), PointF(b.X + b.Width * 0.88f, b.Y + b.Height * 0.68f) };
    g.DrawLines(&p, l2, 3);
}
static void IconChip(Graphics& g, const RectF& b, const Color& c)
{
    Pen p(c, S(1.6f)); p.SetStartCap(LineCapRound); p.SetEndCap(LineCapRound);
    GraphicsPath body; RoundRectPath(body, RectF(b.X + b.Width * 0.24f, b.Y + b.Height * 0.24f, b.Width * 0.52f, b.Height * 0.52f), b.Width * 0.10f);
    g.DrawPath(&p, &body);
    for (int k = 0; k < 3; k++)
    {
        float t = 0.36f + k * 0.14f;
        g.DrawLine(&p, b.X + b.Width * 0.08f, b.Y + b.Height * t, b.X + b.Width * 0.24f, b.Y + b.Height * t);
        g.DrawLine(&p, b.X + b.Width * 0.76f, b.Y + b.Height * t, b.X + b.Width * 0.92f, b.Y + b.Height * t);
        g.DrawLine(&p, b.X + b.Width * t, b.Y + b.Height * 0.08f, b.X + b.Width * t, b.Y + b.Height * 0.24f);
        g.DrawLine(&p, b.X + b.Width * t, b.Y + b.Height * 0.76f, b.X + b.Width * t, b.Y + b.Height * 0.92f);
    }
}

struct Layout
{
    RectF content, side, bMin, bClose;
    RectF nav[3], gh;
    RectF hero, stat[4], strip, bStrip, strip2, bStrip2, folder, field, browse;
    RectF primary, bUninstall, bClean, bExit;
    RectF logCard, logOpen;
    RectF aboutList, aboutKv, bGh, bOpenGame;
};
static Layout GetLayout(int W, int H)
{
    (void)W; (void)H;
    Layout L;
    float o = S(SHADOW);
    auto R = [&](float x, float y, float w, float h) { return RectF(o + S(x), o + S(y), S(w), S(h)); };
    L.content = R(0, 0, CW, CH);
    L.side = R(0, 0, SIDEW, CH);
    L.bClose = R(CW - 24 - 36, 16, 36, 30);
    L.bMin = R(CW - 24 - 36 - 6 - 36, 16, 36, 30);
    for (int i = 0; i < 3; i++) L.nav[i] = R(14, 190 + i * 50, 212, 44);
    L.gh = R(14, CH - 13 - 16 - 10 - 38, 212, 38);
    float mx = 264, mw = 712;
    L.hero = R(mx, 76, mw, 204);
    for (int i = 0; i < 4; i++) L.stat[i] = R(mx + i * 180.5f, 292, 170.5f, 56);
    L.strip = R(mx, 356, mw, 44);
    L.bStrip = R(mx + mw - 9 - 136, 362, 136, 32);
    L.strip2 = R(mx, 406, mw, 44);
    L.bStrip2 = R(mx + mw - 9 - 136, 412, 136, 32);
    L.folder = R(mx, 456, mw, 80);
    L.browse = R(mx + mw - 16 - 118, 490, 118, 38);
    L.field = R(mx + 16, 490, mw - 32 - 8 - 118, 38);
    L.primary = R(mx, 544, 280, 52);
    L.bClean = R(mx + mw - 150, 544, 150, 52);
    L.bUninstall = R(mx + mw - 150 - 8 - 118, 544, 118, 52);
    L.bExit = R(mx + mw - 150, 544, 150, 52);
    L.logCard = R(mx, 76, mw, 462);
    L.logOpen = R(mx + mw - 140, 548, 140, 38);
    L.aboutList = R(mx, 76, 442, 462);
    L.aboutKv = R(mx + 442 + 12, 76, 258, 462);
    L.bOpenGame = R(mx + 442 + 12 + 16, 76 + 462 - 64, 258 - 32, 38);
    L.bGh = R(mx + 442 + 12 + 16, 76 + 462 - 64 - 8 - 38, 258 - 32, 38);
    return L;
}

// Shared by the scene, hit testing and the main button.
static constexpr int BaseAction(bool installed, bool mod, bool launcher)
{
    if (launcher && (installed || !mod)) return BTN_UPDATE_LAUNCHER;
    if (mod) return installed ? BTN_UPDATE : BTN_INSTALL;
    return installed ? BTN_PLAY : -1;
}
static_assert(BaseAction(true,false,false) == BTN_PLAY);
static_assert(BaseAction(false,false,false) == -1);
static_assert(BaseAction(true,true,false) == BTN_UPDATE);
static_assert(BaseAction(true,true,true) == BTN_UPDATE_LAUNCHER);
static_assert(BaseAction(false,true,true) == BTN_INSTALL);
static_assert(BaseAction(false,true,false) == BTN_INSTALL);
static_assert(BaseAction(true,false,true) == BTN_UPDATE_LAUNCHER);
static_assert(BaseAction(false,false,true) == BTN_UPDATE_LAUNCHER);

static int PrimaryBtnId()
{
    if (g_checking.load() || !g_upd.done) return -1;
    if (!g_upd.error)
        return BaseAction(g_upd.installed, g_upd.modAvailable, g_upd.launcherAvailable);
    return g_upd.installed ? BTN_PLAY : BTN_INSTALL;
}

static bool PrimaryEnabled()
{
    return g_state != 1 && !g_gameDir.empty() && PrimaryBtnId() != -1;
}

static void PlayViaSteam(HWND hwnd)
{
    if (!PrimaryEnabled() || PrimaryBtnId() != BTN_PLAY) return;
    if (!LooksLikeGameDir(g_gameDir) || !LoadState(g_gameDir).valid)
    {
        MessageBoxW(hwnd, L"Проверь папку игры и установку сборки.", L"Palworld Reborn", MB_ICONWARNING);
        return;
    }
    if (IsGameRunning())
    {
        MessageBoxW(hwnd, L"Palworld уже запущен.", L"Palworld Reborn", MB_ICONINFORMATION);
        return;
    }
    auto result = ShellExecuteW(hwnd, L"open", L"steam://rungameid/1623730", nullptr, nullptr, SW_SHOWNORMAL);
    if (reinterpret_cast<INT_PTR>(result) <= 32)
        MessageBoxW(hwnd, L"Не удалось открыть Steam. Проверь установку клиента и повтори запуск.", L"Palworld Reborn", MB_ICONERROR);
    else if(prefs.close)PostMessageW(hwnd,WM_CLOSE,0,0);
}

#include "scene.h"
static int HitTest(const Layout& L, POINT pt)
{
    if(live){ RECT rc; GetClientRect(g_hwnd,&rc); return Scene(nullptr,pt,rc.right,rc.bottom); }
    if (InRect(L.bMin, pt.x, pt.y)) return BTN_MIN;
    if (InRect(L.bClose, pt.x, pt.y)) return BTN_CLOSE;
    for (int i = 0; i < 3; i++) if (InRect(L.nav[i], pt.x, pt.y)) return BTN_NAV0 + i;
    if (InRect(L.gh, pt.x, pt.y)) return BTN_GITHUB;
    if (g_page == 0)
    {
        if (g_state == 1)
        {
            if (CanControlRun())
            {
                if (InRect(L.primary, pt.x, pt.y)) return BTN_PAUSE;
                if (InRect(L.bExit, pt.x, pt.y)) return BTN_CANCEL;
            }
            return -1;
        }
        if (InRect(L.primary, pt.x, pt.y)) return PrimaryEnabled() ? PrimaryBtnId() : -1;
        if (InRect(L.bUninstall, pt.x, pt.y)) return BTN_UNINSTALL;
        if (InRect(L.bClean, pt.x, pt.y)) return BTN_CLEAN;
        if (InRect(L.browse, pt.x, pt.y)) return BTN_BROWSE;
        if (!g_gameDir.empty() && InRect(L.field, pt.x, pt.y)) return BTN_OPEN;
    }
    else if (g_page == 1)
    {
        if (InRect(L.logOpen, pt.x, pt.y)) return BTN_OPENLOG;
    }
    else
    {
        if (InRect(L.bGh, pt.x, pt.y)) return BTN_GITHUB;
        if (InRect(L.bOpenGame, pt.x, pt.y)) return BTN_OPEN;
    }
    return -1;
}

struct PaintSurface {
    HDC device=nullptr;
    HBITMAP bitmap=nullptr;
    HGDIOBJ previous=nullptr;
    void* pixels=nullptr;
    int width=0,height=0;

    void reset(){
        if(bitmap){
            SelectObject(device,previous);
            DeleteObject(bitmap);
        }
        if(device)DeleteDC(device);
        device=nullptr;bitmap=nullptr;pixels=nullptr;
    }
    ~PaintSurface(){reset();}

    bool ensure(int w,int h){
        if(bitmap && w==width && h==height)return true;
        reset();
        device=CreateCompatibleDC(nullptr);
        if(!device)return false;
        BITMAPINFO info{};
        info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth=w;
        info.bmiHeader.biHeight=-h;
        info.bmiHeader.biPlanes=1;
        info.bmiHeader.biBitCount=32;
        bitmap=CreateDIBSection(device,&info,DIB_RGB_COLORS,&pixels,nullptr,0);
        if(!bitmap){reset();return false;}
        previous=SelectObject(device,bitmap);
        width=w;height=h;
        return true;
    }
};
static PaintSurface paintSurface;

static void PaintWindow(HWND hwnd)
{
    RECT rc; GetClientRect(hwnd, &rc);
    int W = rc.right, H = rc.bottom;
    if (W <= 0 || H <= 0 || !paintSurface.ensure(W,H)) return;
    void* bits=paintSurface.pixels;
    if(!live)memset(bits,0,size_t(W)*H*4);

    {
        Bitmap bmp(W, H, W * 4, PixelFormat32bppPARGB, (BYTE*)bits);
        Graphics g(&bmp);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
        g.SetPixelOffsetMode(PixelOffsetModeHalf);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);

        if(live) Scene(&g,{-1,-1},W,H);
        else {
        Layout L = GetLayout(W, H);
        float o = S(SHADOW);

        // --- стеклянная подложка (путь нужен и для тени)
        GraphicsPath clip; RoundRectPath(clip, L.content, S(18));

        // --- мягкая тень под окном (только снаружи контента)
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

        // --- фон: тёмное стекло с бирюзовым, синим и фиолетовым свечением
        g.SetClip(&clip);
        {
            LinearGradientBrush bg(PointF(L.content.X, L.content.Y), PointF(L.content.X + L.content.Width * 0.45f, L.content.Y + L.content.Height), Color(255, 7, 18, 32), Color(255, 19, 15, 46));
            g.FillRectangle(&bg, L.content);
            FillRadial(g, L.content.X + S(60), L.content.Y - S(40), S(460), S(330), Color(64, 45, 212, 191), Color(0, 45, 212, 191));
            FillRadial(g, L.content.X + L.content.Width - S(40), L.content.Y + L.content.Height + S(50), S(520), S(390), Color(104, 139, 92, 246), Color(0, 139, 92, 246));
            FillRadial(g, L.content.X + L.content.Width * 0.62f, L.content.Y + S(30), S(400), S(220), Color(38, 56, 189, 248), Color(0, 56, 189, 248));
        }
        g.ResetClip();
        {
            LinearGradientBrush penBrush(PointF(0, L.content.Y), PointF(0, L.content.Y + L.content.Height), Color(118, 255, 255, 255), Color(34, 255, 255, 255));
            Pen bp(&penBrush, S(1.1f));
            g.DrawPath(&bp, &clip);
        }

        // --- боковая панель
        g.SetClip(&clip);
        {
            LinearGradientBrush sbg(PointF(0, L.content.Y), PointF(0, L.content.Y + L.content.Height), Color(140, 3, 9, 20), Color(54, 10, 16, 40));
            g.FillRectangle(&sbg, L.side);
            LinearGradientBrush lgb(PointF(0, L.content.Y), PointF(0, L.content.Y + L.content.Height), Color(0, 255, 255, 255), Color(0, 255, 255, 255));
            Color lc[] = { Color(0, 255, 255, 255), Color(40, 255, 255, 255), Color(30, 255, 255, 255), Color(0, 255, 255, 255) };
            REAL lp[] = { 0.0f, 0.25f, 0.80f, 1.0f };
            lgb.SetInterpolationColors(lc, lp, 4);
            Pen lpen(&lgb, S(1));
            g.DrawLine(&lpen, L.side.X + L.side.Width, L.side.Y, L.side.X + L.side.Width, L.side.Y + L.side.Height);
            LinearGradientBrush tgb(PointF(0, L.content.Y + S(110)), PointF(0, L.content.Y + S(470)), Color(0, 45, 212, 191), Color(0, 139, 92, 246));
            Color tc[] = { Color(0, 45, 212, 191), Color(110, 45, 212, 191), Color(90, 139, 92, 246), Color(0, 139, 92, 246) };
            REAL tp[] = { 0.0f, 0.30f, 0.72f, 1.0f };
            tgb.SetInterpolationColors(tc, tp, 4);
            Pen tpen(&tgb, S(1.2f));
            g.DrawLine(&tpen, L.side.X + L.side.Width, L.content.Y + S(110), L.side.X + L.side.Width, L.content.Y + S(470));
        }
        g.ResetClip();

        FontFamily fam(L"Segoe UI");
        FontFamily famSemi(L"Segoe UI Semibold");
        FontFamily famDisp(L"Bahnschrift");
        FontFamily famMono(L"Consolas");
        bool hasSemi = (famSemi.GetLastStatus() == Ok);
        bool hasDisp = (famDisp.GetLastStatus() == Ok);
        const FontFamily* pSemi = hasSemi ? &famSemi : &fam;
        const FontFamily* pDisp = hasDisp ? &famDisp : &fam;

        bool busy = (g_state == 1);
        bool paused = busy && (g_runMode.load() == 1);
        bool cancelling = busy && (g_runMode.load() == 2);
        bool updReady = g_upd.done && !g_upd.error;
        bool updAvail = updReady && g_upd.modAvailable;
        bool launcherAvail = updReady && g_upd.launcherAvailable;
        bool checking = g_checking.load() || !g_upd.done;
        bool haveGame = !g_gameDir.empty();
        bool haveStats = g_upd.coreCount > 0;
        float phase = (float)(GetTickCount64() % 1400) / 1400.0f;

        // ============================================================ БОКОВАЯ ПАНЕЛЬ
        // эмблема-дракон
        {
            float esz = S(72);
            float ex = L.content.X + S(SIDEW * 0.5f) - esz * 0.5f, ey = L.content.Y + S(24);
            FillRadial(g, ex + esz * 0.5f, ey + esz * 0.5f, S(64), S(64), Color(84, 45, 212, 191), Color(0, 45, 212, 191));
            FillRadial(g, ex + esz * 0.5f, ey + esz * 0.58f, S(54), S(54), Color(52, 139, 92, 246), Color(0, 139, 92, 246));
            if (g_iconBmp) g.DrawImage(g_iconBmp, RectF(ex, ey, esz, esz));
        }
        // словесный знак
        {
            Font fW1(&fam, S(10.5f), FontStyleBold, UnitPixel);
            SolidBrush br1(Color(255, 143, 230, 218));
            DrawTracked(g, L"PALWORLD", fW1, br1, L.content.X + S(SIDEW * 0.5f), L.content.Y + S(106), S(14), S(4.2f), StringAlignmentCenter);

            // REBORN — золотой градиент по контуру букв
            {
                float ty = L.content.Y + S(121), th = S(30);
                Font fT(pDisp, S(27), FontStyleBold, UnitPixel);
                StringFormat sf; sf.SetAlignment(StringAlignmentCenter); sf.SetLineAlignment(StringAlignmentCenter); sf.SetFormatFlags(StringFormatFlagsNoWrap);
                GraphicsPath tp;
                tp.AddString(L"REBORN", 6, pDisp, FontStyleBold, S(27), RectF(L.content.X, ty, S(SIDEW), th), &sf);
                LinearGradientBrush gb(PointF(0, ty), PointF(0, ty + th), Color(255, 254, 243, 199), Color(255, 245, 158, 11));
                Color gc[] = { Color(255, 254, 243, 199), Color(255, 251, 191, 36), Color(255, 245, 158, 11) };
                REAL gp[] = { 0.0f, 0.52f, 1.0f };
                gb.SetInterpolationColors(gc, gp, 3);
                g.FillPath(&gb, &tp);
            }
            // пилюля версии
            {
                std::wstring vs = std::wstring(L"v") + kAppVersion;
                Font fV(&fam, S(10.5f), FontStyleBold, UnitPixel);
                float tw = TextW(g, vs, fV);
                RectF pr(L.content.X + S(SIDEW * 0.5f) - (tw + S(24)) * 0.5f, L.content.Y + S(153), tw + S(24), S(21));
                SolidBrush pb(Color(16, 255, 255, 255));
                Pen pp(Color(26, 255, 255, 255), S(1));
                FillRound(g, pr, S(10.5f), &pb, &pp);
                SolidBrush tb(Color(255, 185, 200, 232));
                DrawTextLeft(g, vs, fV, tb, pr.X, pr.Y, pr.Width, pr.Height, StringAlignmentCenter, StringTrimmingNone);
            }
        }
        // навигация
        {
            const wchar_t* navLab[3] = { g_page==0 ? L"На базу" : L"Обзор", L"Журнал", L"О моде" };
            for (int i = 0; i < 3; i++)
            {
                RectF r = L.nav[i];
                bool act = (g_page == i);
                bool hov = (g_hover == BTN_NAV0 + i) && !act;
                if (act)
                {
                    SolidBrush nb(Color(20, 45, 212, 191));
                    Pen np(Color(92, 45, 212, 191), S(1));
                    FillRound(g, r, S(12), &nb, &np);
                    LinearGradientBrush ng(PointF(r.X, 0), PointF(r.X + r.Width, 0), Color(64, 45, 212, 191), Color(0, 45, 212, 191));
                    FillRound(g, r, S(12), &ng);
                    FillRadial(g, r.X + S(2), r.Y + r.Height * 0.5f, S(22), S(20), Color(130, 45, 212, 191), Color(0, 45, 212, 191));
                    SolidBrush ab(Color(255, 45, 212, 191));
                    FillRound(g, RectF(r.X, r.Y + S(12), S(3), r.Height - S(24)), S(1.5f), &ab);
                }
                else if (hov)
                {
                    SolidBrush hb(Color(14, 255, 255, 255));
                    FillRound(g, r, S(12), &hb);
                }
                Color ic = act ? Color(255, 94, 234, 212) : (hov ? Color(255, 219, 230, 255) : Color(255, 159, 176, 212));
                Color tc = act ? Color(255, 242, 255, 252) : (hov ? Color(255, 219, 230, 255) : Color(255, 159, 176, 212));
                RectF ib(r.X + S(15), r.Y + (r.Height - S(18)) * 0.5f, S(18), S(18));
                if (i == 0) IconGrid(g, ib, ic); else if (i == 1) IconTerm(g, ib, ic); else IconInfo(g, ib, ic);
                Font fN(pSemi, S(13.5f), hasSemi ? FontStyleRegular : FontStyleBold, UnitPixel);
                SolidBrush tb(tc);
                DrawTextLeft(g, navLab[i], fN, tb, r.X + S(44), r.Y, r.Width - S(50), r.Height, StringAlignmentNear, StringTrimmingNone);
            }
        }
        // низ панели: ссылка на GitHub и подпись
        {
            RectF r = L.gh;
            bool hov = (g_hover == BTN_GITHUB);
            SolidBrush fb(Color(hov ? 24 : 9, 255, 255, 255));
            Pen fp(Color(hov ? 54 : 20, 255, 255, 255), S(1));
            FillRound(g, r, S(11), &fb, &fp);
            Color ic = hov ? Color(255, 143, 230, 218) : Color(255, 120, 214, 202);
            RectF ib(r.X + S(11), r.Y + (r.Height - S(16)) * 0.5f, S(16), S(16));
            IconCode(g, ib, ic);
            Font fG(&fam, S(11.5f), FontStyleBold, UnitPixel);
            SolidBrush tb(hov ? Color(255, 240, 247, 255) : Color(255, 201, 214, 240));
            DrawTextLeft(g, L"Репозиторий на GitHub", fG, tb, r.X + S(36), r.Y, r.Width - S(36) - S(26), r.Height, StringAlignmentNear, StringTrimmingEllipsisCharacter);
            RectF ab(r.X + r.Width - S(26), r.Y + (r.Height - S(12)) * 0.5f, S(12), S(12));
            IconArrowNE(g, ab, hov ? Color(255, 143, 230, 218) : Color(255, 127, 147, 187));

            Font fS(&fam, S(10), FontStyleRegular, UnitPixel);
            SolidBrush vb(Color(255, 93, 113, 156));
            DrawTextLeft(g, L"Palworld 1.1.0  ·  build 6044", fS, vb, L.content.X, L.content.Y + CH - S(29), S(SIDEW), S(16), StringAlignmentCenter, StringTrimmingNone);
        }

        // ============================================================ ВЕРХНЯЯ ПОЛОСА
        {
            const wchar_t* pageTitle[3] = { L"Обзор", L"Журнал", L"О моде" };
            const wchar_t* pageSub[3] = { L"Установка и обновление модпака", L"Что делал лаунчер и что делает сейчас", L"Что лаунчер ставит в папку Palworld" };
            Font fT(pDisp, S(20), FontStyleBold, UnitPixel);
            SolidBrush tb(Color(255, 241, 245, 255));
            DrawTextLeft(g, pageTitle[g_page], fT, tb, L.content.X + S(264), L.content.Y + S(9), S(500), S(26), StringAlignmentNear, StringTrimmingNone);
            Font fS(&fam, S(11.5f), FontStyleRegular, UnitPixel);
            SolidBrush sb(Color(255, 128, 149, 192));
            DrawTextLeft(g, pageSub[g_page], fS, sb, L.content.X + S(265), L.content.Y + S(34), S(520), S(16), StringAlignmentNear, StringTrimmingNone);

            LinearGradientBrush dgb(PointF(L.content.X + S(SIDEW), 0), PointF(L.content.X + L.content.Width, 0), Color(0, 255, 255, 255), Color(0, 255, 255, 255));
            Color dc[] = { Color(0, 255, 255, 255), Color(28, 255, 255, 255), Color(28, 255, 255, 255), Color(0, 255, 255, 255) };
            REAL dp[] = { 0.0f, 0.10f, 0.86f, 1.0f };
            dgb.SetInterpolationColors(dc, dp, 4);
            Pen dpen(&dgb, S(1));
            g.DrawLine(&dpen, L.content.X + S(SIDEW), L.content.Y + S(TOPH), L.content.X + L.content.Width, L.content.Y + S(TOPH));

            auto drawCap = [&](const RectF& r, int id, bool close)
            {
                bool hov = (g_hover == id) && (close ? (g_state != 1 || CanControlRun()) : true);
                if (hov)
                {
                    SolidBrush hb(close ? Color(235, 232, 72, 86) : Color(24, 255, 255, 255));
                    FillRound(g, r, S(9), &hb);
                }
                Color pc = hov ? Color(255, 255, 255, 255) : Color(255, 185, 200, 232);
                Pen pen(pc, S(1.6f));
                pen.SetStartCap(LineCapRound); pen.SetEndCap(LineCapRound);
                float cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2, k = S(4.6f);
                if (close) { g.DrawLine(&pen, cx - k, cy - k, cx + k, cy + k); g.DrawLine(&pen, cx - k, cy + k, cx + k, cy - k); }
                else g.DrawLine(&pen, cx - k, cy, cx + k, cy);
            };
            drawCap(L.bMin, BTN_MIN, false);
            drawCap(L.bClose, BTN_CLOSE, true);
        }

        // общие кнопки
        auto drawGhost = [&](const RectF& r, int id, const std::wstring& label, bool enabled, float radius, float fontPx, bool danger = false)
        {
            bool hov = (g_hover == id) && enabled;
            if (danger && hov) { SolidBrush b(Color(36, 255, 96, 110)); Pen p(Color(108, 255, 112, 126), S(1)); FillRound(g, r, S(radius), &b, &p); }
            else if (hov) { SolidBrush b(Color(24, 255, 255, 255)); Pen p(Color(34, 255, 255, 255), S(1)); FillRound(g, r, S(radius), &b, &p); }
            else { SolidBrush b(Color(12, 255, 255, 255)); Pen p(Color(28, 255, 255, 255), S(1)); FillRound(g, r, S(radius), &b, &p); }
            Color tc;
            if (!enabled) tc = Color(255, 120, 136, 172);
            else if (danger && hov) tc = Color(255, 255, 219, 224);
            else if (hov) tc = Color(255, 240, 246, 255);
            else tc = danger ? Color(255, 246, 201, 207) : Color(255, 219, 229, 250);
            Font f(pSemi, S(fontPx), hasSemi ? FontStyleRegular : FontStyleBold, UnitPixel);
            SolidBrush tb(tc);
            DrawTextLeft(g, label, f, tb, r.X, r.Y, r.Width, r.Height, StringAlignmentCenter, StringTrimmingEllipsisCharacter);
        };

        auto drawPrimary = [&](const RectF& r, int id, const std::wstring& label, bool enabled, bool working, int icon = 0)
        {
            // icon: 0 — скачать (обычная кнопка), 1 — пауза, 2 — продолжить, 3 — спиннер (идёт операция)
            bool hov = (g_hover == id) && enabled;
            if (working)
            {
                SolidBrush b(hov ? Color(255, 40, 62, 100) : Color(255, 26, 46, 80));
                Pen p(Color(hov ? 54 : 30, 255, 255, 255), S(1));
                FillRound(g, r, S(14), &b, &p);
                if (icon == 1)
                {
                    // значок «пауза»: две вертикальные полоски
                    SolidBrush ib(Color(255, 253, 230, 138));
                    float bw = S(4.5f), bh = S(16);
                    float cx = r.X + S(34), cy = r.Y + r.Height * 0.5f;
                    FillRound(g, RectF(cx - S(6), cy - bh * 0.5f, bw, bh), S(1.6f), &ib);
                    FillRound(g, RectF(cx + S(1.5f), cy - bh * 0.5f, bw, bh), S(1.6f), &ib);
                    Font f(pDisp, S(16), FontStyleBold, UnitPixel);
                    SolidBrush tb(Color(255, 244, 248, 255));
                    DrawTextLeft(g, label, f, tb, r.X + S(54), r.Y, r.Width - S(70), r.Height, StringAlignmentCenter, StringTrimmingEllipsisCharacter);
                    return;
                }
                float sz = S(18);
                float sx = r.X + S(28), sy = r.Y + (r.Height - sz) * 0.5f;
                Pen sp(Color(56, 255, 255, 255), S(2.4f)); sp.SetStartCap(LineCapRound); sp.SetEndCap(LineCapRound);
                g.DrawArc(&sp, sx, sy, sz, sz, (REAL)(phase * 360.0), 110);
                Pen sp2(Color(255, 94, 234, 212), S(2.4f)); sp2.SetStartCap(LineCapRound); sp2.SetEndCap(LineCapRound);
                g.DrawArc(&sp2, sx, sy, sz, sz, (REAL)(phase * 360.0), 64);
                Font f(pDisp, S(16), FontStyleBold, UnitPixel);
                SolidBrush tb(Color(255, 207, 217, 242));
                DrawTextLeft(g, label, f, tb, r.X + S(54), r.Y, r.Width - S(70), r.Height, StringAlignmentCenter, StringTrimmingEllipsisCharacter);
                return;
            }
            if (!enabled)
            {
                // неактивная кнопка (например, «Установить», когда обновлять нечего)
                SolidBrush b(Color(255, 22, 32, 56));
                Pen p(Color(24, 255, 255, 255), S(1));
                FillRound(g, r, S(14), &b, &p);
                Color ink(255, 108, 122, 156);
                RectF ib(r.X + S(22), r.Y + (r.Height - S(20)) * 0.5f, S(20), S(20));
                IconDownload(g, ib, ink);
                Font f(pDisp, S(16), FontStyleBold, UnitPixel);
                SolidBrush tb(ink);
                DrawTextLeft(g, label, f, tb, r.X + S(50), r.Y, r.Width - S(64), r.Height, StringAlignmentCenter, StringTrimmingEllipsisCharacter);
                return;
            }
            FillRadial(g, r.X + r.Width * 0.5f, r.Y + r.Height * 1.02f, r.Width * 0.62f, S(26), Color(hov ? 96 : 62, 245, 158, 11), Color(0, 245, 158, 11));
            Color c1 = hov ? Color(255, 254, 243, 199) : Color(255, 253, 230, 138);
            Color c2 = hov ? Color(255, 251, 191, 36) : Color(255, 245, 158, 11);
            LinearGradientBrush b(PointF(r.X, r.Y), PointF(r.X + r.Width, r.Y + r.Height), c1, c2);
            FillRound(g, r, S(14), &b);
            Pen hl(Color(110, 255, 255, 255), S(1));
            GraphicsPath hp; RoundRectPath(hp, RectF(r.X + S(1), r.Y + S(1), r.Width - S(2), r.Height - S(2)), S(13));
            g.DrawPath(&hl, &hp);
            Color ink(255, 28, 19, 5);
            RectF ib(r.X + S(22), r.Y + (r.Height - S(20)) * 0.5f, S(20), S(20));
            if (icon == 2)
            {
                // «продолжить»: треугольник
                PointF tri[3] = { PointF(ib.X + S(4), ib.Y + S(1)), PointF(ib.X + S(18), ib.Y + S(10)), PointF(ib.X + S(4), ib.Y + S(19)) };
                SolidBrush tb2(ink);
                g.FillPolygon(&tb2, tri, 3);
            }
            else IconDownload(g, ib, ink);
            Font f(pDisp, S(16), FontStyleBold, UnitPixel);
            SolidBrush tb(ink);
            DrawTextLeft(g, label, f, tb, r.X + S(50), r.Y, r.Width - S(64), r.Height, StringAlignmentCenter, StringTrimmingEllipsisCharacter);
        };

        // ============================================================ СТРАНИЦА: ОБЗОР
        if (g_page == 0)
        {
            // ---- герой-карточка
            {
                RectF r = L.hero;
                GraphicsPath hp; RoundRectPath(hp, r, S(18));
                g.SetClip(&hp);
                LinearGradientBrush hb(PointF(r.X, r.Y), PointF(r.X + r.Width, r.Y + r.Height), Color(208, 18, 36, 62), Color(208, 13, 18, 46));
                g.FillRectangle(&hb, r);
                FillRadial(g, r.X - S(50), r.Y - S(40), S(400), S(270), Color(72, 45, 212, 191), Color(0, 45, 212, 191));
                FillRadial(g, r.X + r.Width - S(20), r.Y - S(50), S(380), S(320), Color(104, 139, 92, 246), Color(0, 139, 92, 246));
                if (g_iconBmp)
                {
                    ImageAttributes ia;
                    ColorMatrix cm = {};
                    cm.m[0][0] = 1; cm.m[1][1] = 1; cm.m[2][2] = 1; cm.m[3][3] = 0.12f; cm.m[4][4] = 1;
                    ia.SetColorMatrix(&cm);
                    float ws = S(300);
                    g.DrawImage(g_iconBmp, RectF(r.X + r.Width - ws + S(34), r.Y + r.Height - ws + S(80), ws, ws), 0, 0, (REAL)g_iconBmp->GetWidth(), (REAL)g_iconBmp->GetHeight(), UnitPixel, &ia);
                }
                g.ResetClip();
                LinearGradientBrush bb(PointF(r.X, r.Y), PointF(r.X + r.Width, r.Y + r.Height), Color(46, 255, 255, 255), Color(20, 255, 255, 255));
                Pen bpen(&bb, S(1));
                g.DrawPath(&bpen, &hp);

                // тексты состояния
                std::wstring chipTxt, h1, hsub; Color chipC;
                if (busy)
                {
                    if (paused)
                    {
                        chipTxt = L"ПАУЗА"; chipC = Color(255, 252, 211, 77);
                        h1 = L"Операция на паузе";
                        hsub = L"Загрузка приостановлена. Нажми «Продолжить», чтобы вернуться.";
                    }
                    else if (cancelling)
                    {
                        chipTxt = L"ОТМЕНА"; chipC = Color(255, 253, 164, 175);
                        h1 = L"Отменяю операцию…";
                        hsub = L"Завершаю текущие загрузки, скачанные файлы останутся на месте.";
                    }
                    else
                    {
                        chipTxt = L"ВЫПОЛНЯЕТСЯ"; chipC = Color(255, 196, 181, 253);
                        h1 = g_status;
                        hsub = L"Файлы сверяются по SHA-256. Игру не запускай до конца установки.";
                    }
                }
                else if (g_state == 2)
                {
                    chipTxt = L"ГОТОВО"; chipC = Color(255, 110, 231, 183);
                    h1 = g_status.empty() ? L"Готово!" : g_status;
                    hsub = FirstLine(g_lastMsg);
                }
                else if (g_state == 3)
                {
                    chipTxt = L"ОШИБКА"; chipC = Color(255, 253, 164, 175);
                    h1 = g_status.empty() ? L"Что-то пошло не так" : g_status;
                    hsub = FirstLine(g_lastMsg);
                }
                else if (!haveGame)
                {
                    chipTxt = L"ГОТОВ К РАБОТЕ"; chipC = Color(255, 94, 234, 212);
                    h1 = L"Готов к установке";
                    hsub = L"Palworld не найден — укажи папку игры ниже.";
                }
                else if (checking)
                {
                    chipTxt = L"ПРОВЕРКА ОБНОВЛЕНИЙ"; chipC = Color(255, 196, 181, 253);
                    h1 = L"Проверяю обновления…";
                    hsub = L"Сверяю manifest.txt с файлами на диске.";
                }
                else if (g_upd.error)
                {
                    chipTxt = L"НЕТ СВЯЗИ С GITHUB"; chipC = Color(255, 253, 164, 175);
                    h1 = L"Не удалось проверить обновления";
                    hsub = g_upd.needGameDir ? L"Palworld не найден — укажи папку игры ниже." : g_upd.err;
                }
                else if (g_upd.available)
                {
                    chipC = Color(255, 252, 211, 77);
                    chipTxt = L"ДОСТУПНО ОБНОВЛЕНИЕ";
                    if (g_upd.modAvailable && g_upd.launcherAvailable)
                    {
                        h1 = L"Доступно обновление v" + g_upd.version;
                        hsub = L"Сначала лаунчер v" + g_upd.launcherVersion + L", затем файлы сборки: " + std::to_wstring(g_upd.modFiles) + L" файлов  ·  " + FmtSize(g_upd.modBytes);
                    }
                    else if (g_upd.modAvailable)
                    {
                        h1 = L"Доступно обновление v" + g_upd.version;
                        hsub = L"Сборка модов: файлов " + std::to_wstring(g_upd.modFiles) + L"  ·  " + FmtSize(g_upd.modBytes);
                    }
                    else
                    {
                        h1 = L"Доступно обновление лаунчера v" + g_upd.launcherVersion;
                        hsub = L"Лаунчер обновится и перезапустится  ·  сборка модов v" + g_upd.version + L" актуальна";
                    }
                }
                else
                {
                    chipTxt = L"ВСЁ АКТУАЛЬНО"; chipC = Color(255, 110, 231, 183);
                    h1 = L"Установлена последняя версия";
                    hsub = L"Версия v" + g_upd.version + L"  ·  Palworld 1.1.0 (build 6044)  ·  изменений нет";
                }

                // чип-статус
                {
                    Font fC(&fam, S(9.5f), FontStyleBold, UnitPixel);
                    float tw = TrackedWidth(g, chipTxt, fC, S(1.2f));
                    float cw = S(23) + tw + S(13), ch = S(26);
                    RectF cr(r.X + S(24), r.Y + S(19), cw, ch);
                    SolidBrush cb(Tint(chipC, 34));
                    Pen cp(Tint(chipC, 96), S(1));
                    FillRound(g, cr, S(13), &cb, &cp);
                    float pulse = ((busy && !paused) || (g_state == 0 && haveGame && checking)) ? (0.55f + 0.45f * sinf(phase * 6.2831853f)) : 1.0f;
                    float dx = cr.X + S(12.5f), dy = cr.Y + ch * 0.5f, ds = S(7);
                    FillRadial(g, dx, dy, S(11), S(11), Tint(chipC, (int)(96 * pulse)), Tint(chipC, 0));
                    SolidBrush db(Tint(chipC, (int)(255 * pulse)));
                    g.FillEllipse(&db, dx - ds * 0.5f, dy - ds * 0.5f, ds, ds);
                    SolidBrush tb(chipC);
                    DrawTracked(g, chipTxt, fC, tb, cr.X + S(23), cr.Y, ch, S(1.2f));
                }
                // заголовок и подпись
                {
                    Font fH(pDisp, S(28), FontStyleBold, UnitPixel);
                    SolidBrush tb(Color(255, 248, 250, 252));
                    DrawTextLeft(g, h1, fH, tb, r.X + S(24), r.Y + S(49), r.Width - S(48), S(38), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                    Font fS(&fam, S(12.5f), FontStyleRegular, UnitPixel);
                    SolidBrush sb(Color(255, 169, 188, 220));
                    DrawTextLeft(g, hsub, fS, sb, r.X + S(24), r.Y + S(90), r.Width - S(48), S(20), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                }
                // прогресс
                {
                    RectF bar(r.X + S(24), r.Y + r.Height - S(18) - S(10), r.Width - S(48), S(10));
                    float frac = 0; std::wstring info, pct;
                    if (busy)
                    {
                        if (g_total > 0) frac = (float)g_done / (float)g_total;
                        info = g_progInfo.empty() ? L"Подготовка…" : g_progInfo;
                        if (paused) info = L"Пауза  ·  " + info;
                        if (g_total > 0) { wchar_t b[24]; swprintf_s(b, L"%d%%", (int)(frac * 100 + 0.5f)); pct = b; }
                    }
                    else if (g_state == 2) { frac = 1.0f; info = L"Операция завершена"; pct = L"100%"; }
                    else if (launcherAvail && updAvail) { frac = 0; info = L"Сначала лаунчер v" + g_upd.launcherVersion + L", затем файлы сборки: " + std::to_wstring(g_upd.modFiles) + L" файлов"; pct = L"0%"; }
                    else if (launcherAvail) { frac = 1.0f; info = L"Сборка модов актуальна  ·  доступен лаунчер v" + g_upd.launcherVersion; pct = L"100%"; }
                    else if (updAvail) { frac = 0; info = L"Готово к загрузке: " + std::to_wstring(g_upd.modFiles) + L" файлов"; pct = L"0%"; }
                    else if (updReady) { frac = 1.0f; info = L"Изменений нет — всё на месте"; pct = L"100%"; }
                    else if (g_state == 0 && !haveGame) { info = L"Жду папку игры"; }
                    float rowY = bar.Y - S(29);
                    Font fI(&fam, S(12), FontStyleRegular, UnitPixel);
                    SolidBrush ib(Color(255, 182, 198, 230));
                    float pctW = S(84);
                    DrawTextLeft(g, info, fI, ib, r.X + S(24), rowY, r.Width - S(48) - pctW, S(22), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                    if (!pct.empty())
                    {
                        Font fP(pDisp, S(21), FontStyleBold, UnitPixel);
                        SolidBrush pb(Color(255, 253, 230, 138));
                        DrawTextLeft(g, pct, fP, pb, r.X + r.Width - S(24) - pctW, rowY, pctW, S(22), StringAlignmentFar, StringTrimmingNone);
                    }
                    SolidBrush trb(Color(184, 3, 6, 16));
                    Pen trp(Color(20, 255, 255, 255), S(1));
                    FillRound(g, bar, S(5), &trb, &trp);
                    if (frac > 0.002f || (busy && g_total <= 0))
                    {
                        GraphicsPath bc; RoundRectPath(bc, bar, S(5)); g.SetClip(&bc);
                        if (busy && g_total <= 0)
                        {
                            float segW = bar.Width * 0.30f;
                            float x = bar.X - segW + (bar.Width + segW) * phase;
                            LinearGradientBrush fill(PointF(x, 0), PointF(x + segW, 0), Color(0, 45, 212, 191), Color(0, 45, 212, 191));
                            Color cols[] = { Color(0, 45, 212, 191), Color(255, 94, 234, 212), Color(255, 167, 139, 250), Color(0, 251, 191, 36) };
                            REAL pos[] = { 0.0f, 0.30f, 0.72f, 1.0f };
                            fill.SetInterpolationColors(cols, pos, 4);
                            g.FillRectangle(&fill, x, bar.Y, segW, bar.Height);
                        }
                        else if (frac > 0.002f)
                        {
                            float w = bar.Width * frac;
                            if (w < S(10)) w = S(10);
                            if (w > bar.Width) w = bar.Width;
                            LinearGradientBrush fill(PointF(bar.X, 0), PointF(bar.X + bar.Width, 0), Color(255, 45, 212, 191), Color(255, 251, 191, 36));
                            Color cols[] = { Color(255, 45, 212, 191), Color(255, 56, 189, 248), Color(255, 167, 139, 250), Color(255, 251, 191, 36) };
                            REAL pos[] = { 0.0f, 0.35f, 0.70f, 1.0f };
                            fill.SetInterpolationColors(cols, pos, 4);
                            g.FillRectangle(&fill, bar.X, bar.Y, w, bar.Height);
                            if (busy && !paused)
                            {
                                float sw = S(70);
                                float sx = bar.X + (bar.Width + sw) * phase - sw;
                                LinearGradientBrush sheen(PointF(sx, 0), PointF(sx + sw, 0), Color(0, 255, 255, 255), Color(0, 255, 255, 255));
                                Color sc[] = { Color(0, 255, 255, 255), Color(60, 255, 255, 255), Color(0, 255, 255, 255) };
                                REAL sp[] = { 0.0f, 0.5f, 1.0f };
                                sheen.SetInterpolationColors(sc, sp, 3);
                                g.FillRectangle(&sheen, sx, bar.Y, sw, bar.Height);
                            }
                        }
                        g.ResetClip();
                    }
                }
            }

            // ---- плитки со сводкой
            {
                const wchar_t* statK[4] = { L"ФАЙЛОВ ЯДРА", L"ПАКОВ", L"ОБЪЁМ", L"ПОТОКОВ" };
                Color statC[4] = { Color(255, 45, 212, 191), Color(255, 56, 189, 248), Color(255, 167, 139, 250), Color(255, 251, 191, 36) };
                std::wstring statV[4], statS[4];
                if (haveStats)
                {
                    statV[0] = std::to_wstring(g_upd.coreCount);
                    statV[1] = std::to_wstring(g_upd.pakCount);
                    statV[2] = FmtSize(g_upd.totalBytes);
                }
                else { statV[0] = L"—"; statV[1] = L"—"; statV[2] = L"—"; }
                statV[3] = std::to_wstring(g_streamsNow.load()); statS[3] = L"параллельно";
                for (int i = 0; i < 4; i++)
                {
                    RectF r = L.stat[i];
                    SolidBrush fb(Color(158, 14, 25, 48));
                    Pen fp(Color(20, 255, 255, 255), S(1));
                    FillRound(g, r, S(14), &fb, &fp);
                    FillRadial(g, r.X + S(1), r.Y + r.Height * 0.5f, S(24), S(28), Tint(statC[i], 70), Tint(statC[i], 0));
                    SolidBrush ab(statC[i]);
                    FillRound(g, RectF(r.X, r.Y + S(14), S(2.5f), r.Height - S(28)), S(1.2f), &ab);
                    Font fK(&fam, S(9), FontStyleBold, UnitPixel);
                    SolidBrush kb(Color(255, 128, 149, 192));
                    DrawTracked(g, statK[i], fK, kb, r.X + S(15), r.Y + S(8), S(13), S(1.4f));
                    Font fV(pDisp, S(16), FontStyleBold, UnitPixel);
                    SolidBrush vb(Color(255, 243, 247, 255));
                    DrawTextLeft(g, statV[i], fV, vb, r.X + S(15), r.Y + S(22), r.Width - S(24), S(26), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                    if (!statS[i].empty())
                    {
                        float vw = TextW(g, statV[i], fV);
                        Font fSS(&fam, S(10.5f), FontStyleRegular, UnitPixel);
                        SolidBrush sb2(Color(255, 143, 164, 207));
                        DrawTextLeft(g, statS[i], fSS, sb2, r.X + S(15) + vw + S(5), r.Y + S(22), S(110), S(26), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                    }
                }
            }

            // ---- полосы статуса: сборка модов и лаунчер (только информация; кнопка одна — главная)
            {
                auto drawStrip = [&](const RectF& strip, Color sc, Color stc, const std::wstring& text, bool pulseOn)
                {
                    SolidBrush fb(Tint(sc, 22));
                    Pen fp(Tint(sc, 72), S(1));
                    FillRound(g, strip, S(14), &fb, &fp);
                    float pulse = pulseOn ? (0.5f + 0.5f * sinf(phase * 6.2831853f)) : 1.0f;
                    float dx = strip.X + S(20.5f), dy = strip.Y + strip.Height * 0.5f, ds = S(9);
                    FillRadial(g, dx, dy, S(14), S(14), Tint(sc, (int)(110 * pulse)), Tint(sc, 0));
                    SolidBrush db(Tint(sc, (int)(255 * pulse)));
                    g.FillEllipse(&db, dx - ds * 0.5f, dy - ds * 0.5f, ds, ds);
                    Font fB(pSemi, S(12.5f), hasSemi ? FontStyleRegular : FontStyleBold, UnitPixel);
                    SolidBrush tb(stc);
                    DrawTextLeft(g, text, fB, tb, strip.X + S(36), strip.Y, strip.Width - S(36) - S(20), strip.Height, StringAlignmentNear, StringTrimmingEllipsisCharacter);
                };

                const Color cViolet(255, 167, 139, 250), cVioletT(255, 221, 211, 255);
                const Color cGreen(255, 52, 211, 153), cGreenT(255, 198, 245, 227);
                const Color cAmber(255, 251, 191, 36), cAmberT(255, 254, 243, 199);
                const Color cRed(255, 253, 164, 175), cRedT(255, 255, 214, 168);

                // --- сборка модов
                {
                    Color sc = cGreen, stc = cGreenT; std::wstring text; bool pul = false;
                    bool busyMod = busy && (g_lastOp == OP_UPDATE || g_lastOp == OP_ONLINE || g_lastOp == OP_INSTALL);
                    if (busyMod)
                    {
                        sc = cViolet; stc = cVioletT; pul = true;
                        bool onl = (g_lastOp == OP_ONLINE || g_lastOp == OP_INSTALL);
                        text = onl ? L"Сборка модов: устанавливаю из интернета…" : L"Сборка модов: обновляю с GitHub…";
                    }
                    else if (checking) { sc = cViolet; stc = cVioletT; pul = true; text = L"Сборка модов: проверяю обновления…"; }
                    else if (g_upd.error) { sc = cRed; stc = cRedT; text = g_upd.needGameDir ? L"Сборка модов: укажи папку игры" : (L"Сборка модов: GitHub недоступен — " + g_upd.err); }
                    else if (g_upd.modAvailable)
                    {
                        sc = cAmber; stc = cAmberT;
                        text = L"Сборка модов: доступно обновление v" + g_upd.version;
                        if (g_upd.modFiles > 0) text += L"  ·  файлов: " + std::to_wstring(g_upd.modFiles) + L", " + FmtSize(g_upd.modBytes);
                    }
                    else { text = L"Сборка модов: установлена последняя версия — v" + g_upd.version; }
                    drawStrip(L.strip, sc, stc, text, pul);
                }
                // --- лаунчер
                {
                    Color sc = cGreen, stc = cGreenT; std::wstring text; bool pul = false;
                    if (busy && g_lastOp == OP_LAUNCHER)
                    {
                        sc = cViolet; stc = cVioletT; pul = true;
                        text = L"Лаунчер: скачиваю новую версию…";
                    }
                    else if (checking) { sc = cViolet; stc = cVioletT; pul = true; text = L"Лаунчер: проверяю обновления…"; }
                    else if (g_upd.error) { sc = cRed; stc = cRedT; text = L"Лаунчер: нет связи с GitHub"; }
                    else if (g_upd.launcherAvailable)
                    {
                        sc = cAmber; stc = cAmberT;
                        text = L"Лаунчер: доступно обновление v" + g_upd.launcherVersion + L"  ·  " + FmtSize(g_upd.launcherSize) + L" — обновится первым, до файлов сборки";
                    }
                    else { text = L"Лаунчер: последняя версия — v" + std::wstring(kAppVersion); }
                    drawStrip(L.strip2, sc, stc, text, pul);
                }
            }

            // ---- карточка «папка игры»
            {
                SolidBrush fb(Color(158, 14, 25, 48));
                Pen fp(Color(20, 255, 255, 255), S(1));
                FillRound(g, L.folder, S(16), &fb, &fp);
                Font fL(&fam, S(9.5f), FontStyleBold, UnitPixel);
                SolidBrush lb(Color(255, 128, 149, 192));
                DrawTracked(g, L"ПАПКА ИГРЫ", fL, lb, L.folder.X + S(16), L.folder.Y + S(9), S(16), S(1.4f));
                // статус-пилюля
                {
                    bool ok = haveGame;
                    Color pc = ok ? Color(255, 110, 231, 183) : Color(255, 252, 211, 77);
                    std::wstring ptxt = ok ? L"Palworld найден" : L"не найдена";
                    Font fP(&fam, S(10), FontStyleBold, UnitPixel);
                    float tw = TextW(g, ptxt, fP);
                    float pw = S(19) + tw + S(11), ph = S(20);
                    RectF pr(L.folder.X + L.folder.Width - S(16) - pw, L.folder.Y + S(9), pw, ph);
                    SolidBrush pb(Tint(pc, 28));
                    Pen pp(Tint(pc, 70), S(1));
                    FillRound(g, pr, S(10), &pb, &pp);
                    SolidBrush db(pc);
                    g.FillEllipse(&db, pr.X + S(9), pr.Y + ph * 0.5f - S(2.5f), S(5), S(5));
                    SolidBrush tb(pc);
                    DrawTextLeft(g, ptxt, fP, tb, pr.X + S(19), pr.Y, pw - S(24), ph, StringAlignmentNear, StringTrimmingNone);
                }
                // поле пути: клик по нему открывает папку игры в проводнике
                {
                    bool hovF = (g_hover == BTN_OPEN) && haveGame && !busy;
                    SolidBrush fbg(hovF ? Color(190, 9, 22, 36) : Color(160, 4, 8, 20));
                    Pen fpen(hovF ? Color(150, 94, 234, 212) : Color(22, 255, 255, 255), S(1));
                    FillRound(g, L.field, S(11), &fbg, &fpen);
                    RectF ib(L.field.X + S(12), L.field.Y + (L.field.Height - S(15)) * 0.5f, S(15), S(15));
                    IconFolder(g, ib, Color(255, 94, 234, 212));
                    std::wstring shown = haveGame ? g_gameDir : L"Palworld не найден — нажми «Обзор…»";
                    Font fF(&fam, S(12.5f), FontStyleRegular, UnitPixel);
                    SolidBrush tb(haveGame ? (hovF ? Color(255, 242, 255, 252) : Color(255, 230, 236, 251)) : Color(255, 139, 157, 196));
                    float fw = L.field.Width - S(36) - (haveGame ? S(44) : S(14));
                    DrawTextLeft(g, shown, fF, tb, L.field.X + S(36), L.field.Y, fw, L.field.Height, StringAlignmentNear, haveGame ? StringTrimmingEllipsisPath : StringTrimmingEllipsisCharacter);
                    if (haveGame)
                    {
                        RectF eb(L.field.X + L.field.Width - S(13) - S(17), L.field.Y + (L.field.Height - S(17)) * 0.5f, S(17), S(17));
                        IconExternal(g, eb, hovF ? Color(255, 94, 234, 212) : Color(255, 142, 162, 200));
                    }
                }
                drawGhost(L.browse, BTN_BROWSE, L"Обзор…", !busy, 11, 12.5f, false);
            }

            // ---- кнопки действий
            {
                std::wstring lab;
                int pid = PrimaryBtnId();
                if (busy)
                {
                    if (CanControlRun())
                    {
                        if (cancelling)
                        {
                            drawPrimary(L.primary, BTN_PAUSE, L"Отменяю…", false, true, 3);
                            drawGhost(L.bExit, BTN_CANCEL, L"Отменяю…", false, 14, 12.5f, true);
                        }
                        else if (paused)
                        {
                            drawPrimary(L.primary, BTN_PAUSE, L"Продолжить", true, false, 2);
                            drawGhost(L.bExit, BTN_CANCEL, L"Отмена", true, 14, 12.5f, true);
                        }
                        else
                        {
                            drawPrimary(L.primary, BTN_PAUSE, L"Пауза", true, true, 1);
                            drawGhost(L.bExit, BTN_CANCEL, L"Отмена", true, 14, 12.5f, true);
                        }
                    }
                    else
                    {
                        lab = (g_lastOp == OP_UPDATE) ? L"Обновляю…" : (g_lastOp == OP_UNINSTALL) ? L"Удаляю…" : (g_lastOp == OP_CLEAN) ? L"Чищу…" : L"Устанавливаю…";
                        drawPrimary(L.primary, pid, lab, false, true, 3);
                        drawGhost(L.bExit, BTN_EXIT, L"Подожди…", false, 14, 12.5f, false);
                    }
                }
                else
                {
                    bool en = PrimaryEnabled();
                    if (en && pid == BTN_UPDATE_LAUNCHER) lab = (g_upd.modAvailable && g_upd.installed) ? (L"Обновить до v" + g_upd.version) : L"Обновить лаунчер";
                    else if (en && pid == BTN_UPDATE) lab = L"Обновить до v" + g_upd.version;
                    else if (en && pid == BTN_PLAY) lab = L"Играть";
                    else lab = L"Установить";
                    drawPrimary(L.primary, pid, lab, en, false, 0);
                    drawGhost(L.bUninstall, BTN_UNINSTALL, L"Удалить", true, 14, 12.5f, false);
                    drawGhost(L.bClean, BTN_CLEAN, L"Очистить игру", true, 14, 12.5f, true);
                }
            }
        }
        // ============================================================ СТРАНИЦА: ЖУРНАЛ
        else if (g_page == 1)
        {
            SolidBrush cb(Color(170, 6, 10, 24));
            Pen cp(Color(20, 255, 255, 255), S(1));
            FillRound(g, L.logCard, S(16), &cb, &cp);
            GraphicsPath lc; RoundRectPath(lc, L.logCard, S(16));
            g.SetClip(&lc);
            std::vector<std::wstring> lines;
            { std::lock_guard<std::mutex> lk(g_logMx); lines = g_logLines; }
            Font fL(&famMono, S(11.5f), FontStyleRegular, UnitPixel);
            float lineH = S(18.5f);
            float lx = L.logCard.X + S(16), lw = L.logCard.Width - S(32);
            float y0 = L.logCard.Y + S(13);
            int maxLines = (int)((L.logCard.Height - S(22)) / lineH);
            if (maxLines < 1) maxLines = 1;
            if (lines.empty())
            {
                Font fE(&fam, S(12.5f), FontStyleRegular, UnitPixel);
                SolidBrush ph(Color(255, 110, 130, 170));
                DrawTextLeft(g, L"Пока пусто. Запусти установку или проверку — всё появится здесь.", fE, ph, L.logCard.X + S(16), L.logCard.Y + L.logCard.Height * 0.5f - S(12), L.logCard.Width - S(32), S(24), StringAlignmentCenter, StringTrimmingNone);
            }
            else
            {
                int start = (int)lines.size() - maxLines; if (start < 0) start = 0;
                float y = y0;
                float timeW = S(62);
                for (int i = start; i < (int)lines.size(); i++)
                {
                    const std::wstring& s = lines[i];
                    std::wstring tm, msg;
                    if (s.size() > 20 && s[19] == L' ') { tm = s.substr(11, 8); msg = s.substr(20); }
                    else msg = s;
                    if (!tm.empty())
                    {
                        SolidBrush tb(Color(255, 95, 115, 156));
                        DrawTextLeft(g, tm, fL, tb, lx, y, timeW, lineH, StringAlignmentNear, StringTrimmingNone);
                    }
                    Color mc(255, 182, 198, 230);
                    if (msg.find(L"ОШИБКА") != std::wstring::npos || msg.find(L"ERROR") != std::wstring::npos || msg.find(L"error=") != std::wstring::npos) mc = Color(255, 255, 143, 160);
                    else if (msg.find(L"завершен") != std::wstring::npos || msg.find(L"Готово") != std::wstring::npos || msg.find(L"RESULT OK") != std::wstring::npos) mc = Color(255, 126, 240, 180);
                    SolidBrush mb(mc);
                    DrawTextLeft(g, msg, fL, mb, lx + timeW + S(10), y, lw - timeW - S(10), lineH, StringAlignmentNear, StringTrimmingEllipsisCharacter);
                    y += lineH;
                }
            }
            g.ResetClip();
            // подвал страницы журнала
            {
                Font fK(&fam, S(9.5f), FontStyleBold, UnitPixel);
                SolidBrush kb(Color(255, 128, 149, 192));
                DrawTracked(g, L"ФАЙЛ ЖУРНАЛА", fK, kb, L.content.X + S(264), L.content.Y + S(546), S(15), S(1.4f));
                Font fP(&fam, S(12), FontStyleRegular, UnitPixel);
                SolidBrush pb(Color(255, 201, 214, 240));
                DrawTextLeft(g, g_logPath, fP, pb, L.content.X + S(264), L.content.Y + S(562), S(712 - 152), S(22), StringAlignmentNear, StringTrimmingEllipsisPath);
                drawGhost(L.logOpen, BTN_OPENLOG, L"Открыть лог", true, 11, 12.5f, false);
            }
        }
        // ============================================================ СТРАНИЦА: О МОДЕ
        else
        {
            // список компонентов
            {
                SolidBrush lb(Color(158, 14, 25, 48));
                Pen lp(Color(20, 255, 255, 255), S(1));
                FillRound(g, L.aboutList, S(16), &lb, &lp);
                struct Comp { const wchar_t* name; const wchar_t* desc; int icon; Color c; };
                Comp comps[5] = {
                    { L"PalworldExtended Balanced 1.5.3", L"Квесты, боссы, сложности и правки баланса", 0, Color(255, 251, 191, 36) },
                    { L"Aurora (PalboxUI)", L"Оверлей по F10: задания, карта, настройки", 1, Color(255, 45, 212, 191) },
                    { L"HUD Locator 2.14.1", L"Метки на палов, игроков, сундуки и яйца  ·  Alt+F6", 2, Color(255, 167, 139, 250) },
                    { L"104 пака", L"Скины крыльев, тела, причёски, сеты, оружие и другое", 3, Color(255, 56, 189, 248) },
                    { L"Ядро", L"UE4SS 4.0.0  ·  PalSchema 0.6.72  ·  загрузка в 8 потоков", 4, Color(255, 244, 114, 182) },
                };
                float rowH = (L.aboutList.Height - S(12)) / 5.0f;
                for (int i = 0; i < 5; i++)
                {
                    RectF rr(L.aboutList.X + S(8), L.aboutList.Y + S(6) + rowH * i, L.aboutList.Width - S(16), rowH);
                    if (i > 0)
                    {
                        LinearGradientBrush sep(PointF(rr.X + S(8), 0), PointF(rr.X + rr.Width - S(8), 0), Color(0, 255, 255, 255), Color(0, 255, 255, 255));
                        Color sc[] = { Color(0, 255, 255, 255), Color(18, 255, 255, 255), Color(0, 255, 255, 255) };
                        REAL sp[] = { 0.0f, 0.5f, 1.0f };
                        sep.SetInterpolationColors(sc, sp, 3);
                        Pen spen(&sep, S(1));
                        g.DrawLine(&spen, rr.X + S(8), rr.Y, rr.X + rr.Width - S(8), rr.Y);
                    }
                    Color c = comps[i].c;
                    float isz = S(38);
                    RectF ib(rr.X + S(10), rr.Y + (rowH - isz) * 0.5f, isz, isz);
                    SolidBrush ico(Tint(c, 34));
                    Pen icp(Tint(c, 88), S(1));
                    FillRound(g, ib, S(11), &ico, &icp);
                    RectF gl(ib.X + S(9.5f), ib.Y + S(9.5f), S(19), S(19));
                    if (comps[i].icon == 0) IconShield(g, gl, c);
                    else if (comps[i].icon == 1) IconWindow(g, gl, c);
                    else if (comps[i].icon == 2) IconTarget(g, gl, c);
                    else if (comps[i].icon == 3) IconLayers(g, gl, c);
                    else IconChip(g, gl, c);
                    Font fN(&fam, S(13.5f), FontStyleBold, UnitPixel);
                    SolidBrush nb(Color(255, 243, 247, 255));
                    DrawTextLeft(g, comps[i].name, fN, nb, rr.X + S(62), rr.Y + rowH * 0.5f - S(21), rr.Width - S(72), S(20), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                    Font fD(&fam, S(11.5f), FontStyleRegular, UnitPixel);
                    SolidBrush db(Color(255, 148, 168, 208));
                    DrawTextLeft(g, comps[i].desc, fD, db, rr.X + S(62), rr.Y + rowH * 0.5f + S(1), rr.Width - S(72), S(18), StringAlignmentNear, StringTrimmingEllipsisCharacter);
                }
            }
            // колонка «сборка»
            {
                SolidBrush kb(Color(158, 14, 25, 48));
                Pen kp(Color(20, 255, 255, 255), S(1));
                FillRound(g, L.aboutKv, S(16), &kb, &kp);
                Font fK(&fam, S(9.5f), FontStyleBold, UnitPixel);
                SolidBrush kbr(Color(255, 128, 149, 192));
                DrawTracked(g, L"СБОРКА", fK, kbr, L.aboutKv.X + S(16), L.aboutKv.Y + S(13), S(15), S(1.4f));
                const wchar_t* kk[7] = { L"Игра", L"Build", L"Файлов ядра", L"Паков", L"Объём", L"Потоков", L"Лаунчер" };
                std::wstring vv[7] = { L"Palworld 1.1.0", L"6044",
                    haveStats ? std::to_wstring(g_upd.coreCount) : L"—", haveStats ? std::to_wstring(g_upd.pakCount) : L"—",
                    haveStats ? FmtSize(g_upd.totalBytes) : L"—", L"8", std::wstring(L"v") + kAppVersion };
                float ky = L.aboutKv.Y + S(36), kh = S(31);
                for (int i = 0; i < 7; i++)
                {
                    if (i > 0) { Pen sp(Color(14, 255, 255, 255), S(1)); g.DrawLine(&sp, L.aboutKv.X + S(16), ky, L.aboutKv.X + L.aboutKv.Width - S(16), ky); }
                    Font f1(&fam, S(12), FontStyleRegular, UnitPixel);
                    SolidBrush b1(Color(255, 148, 168, 208));
                    DrawTextLeft(g, kk[i], f1, b1, L.aboutKv.X + S(16), ky, S(120), kh, StringAlignmentNear, StringTrimmingNone);
                    Font f2(pDisp, S(13.5f), FontStyleBold, UnitPixel);
                    SolidBrush b2(Color(255, 238, 244, 255));
                    DrawTextLeft(g, vv[i], f2, b2, L.aboutKv.X + S(16), ky, L.aboutKv.Width - S(32), kh, StringAlignmentFar, StringTrimmingNone);
                    ky += kh;
                }
                // кнопки внизу колонки
                {
                    RectF r = L.bGh;
                    bool hov = (g_hover == BTN_GITHUB);
                    SolidBrush b(Color(46, 45, 212, 191));
                    Pen p(Color(hov ? 140 : 92, 45, 212, 191), S(1));
                    FillRound(g, r, S(11), &b, &p);
                    LinearGradientBrush gb(PointF(r.X, 0), PointF(r.X + r.Width, 0), Color(hov ? 76 : 48, 45, 212, 191), Color(24, 56, 189, 248));
                    FillRound(g, r, S(11), &gb);
                    Font f(&fam, S(12.5f), FontStyleBold, UnitPixel);
                    std::wstring lab = L"Открыть на GitHub";
                    float tw = TextW(g, lab, f);
                    float total = S(15) + S(8) + tw;
                    float sx = r.X + (r.Width - total) * 0.5f;
                    RectF ib(sx, r.Y + (r.Height - S(15)) * 0.5f, S(15), S(15));
                    IconCode(g, ib, Color(255, 94, 234, 212));
                    SolidBrush tb(Color(255, 242, 255, 252));
                    DrawTextLeft(g, lab, f, tb, sx + S(23), r.Y, tw + S(12), r.Height, StringAlignmentNear, StringTrimmingNone);
                }
                drawGhost(L.bOpenGame, BTN_OPEN, L"Открыть папку игры", haveGame, 11, 12.5f, false);
                {
                    Font fN(&fam, S(10.5f), FontStyleRegular, UnitPixel);
                    SolidBrush nb(Color(255, 98, 118, 159));
                    DrawTextLeft(g, L"Только свой или приватный сервер", fN, nb, L.aboutKv.X + S(8), L.aboutKv.Y + L.aboutKv.Height - S(22), L.aboutKv.Width - S(16), S(14), StringAlignmentCenter, StringTrimmingNone);
                }
            }
        }

        // ============================================================ ПОДПИСЬ ВНИЗУ
        {
            Font fF(&fam, S(10.5f), FontStyleRegular, UnitPixel);
            SolidBrush tb(Color(255, 98, 118, 159));
            DrawTextLeft(g, L"Palworld 1.1.0  ·  build 6044  ·  Aurora  ·  UE4SS  ·  PalSchema", fF, tb, L.content.X + S(264), L.content.Y + CH - S(29), S(520), S(16), StringAlignmentNear, StringTrimmingEllipsisCharacter);
            DrawTextLeft(g, std::wstring(L"v") + kAppVersion, fF, tb, L.content.X + CW - S(24) - S(80), L.content.Y + CH - S(29), S(80), S(16), StringAlignmentFar, StringTrimmingNone);
        }
    }

    }
    RECT wr; GetWindowRect(hwnd, &wr);
    POINT ptDst{ wr.left, wr.top };
    SIZE sz{ W, H };
    POINT ptSrc{ 0, 0 };
    BLENDFUNCTION bf{ AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
    UpdateLayeredWindow(hwnd,nullptr,&ptDst,&sz,paintSurface.device,&ptSrc,0,&bf,ULW_ALPHA);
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

static void StartWorker(int op, bool elevated, bool resumeMods=false)
{
    if (g_state == 1) return;
    if (op != OP_LAUNCHER && (g_gameDir.empty() || !LooksLikeGameDir(g_gameDir)))
    {
        MessageBoxW(g_hwnd, L"Сначала выбери папку игры.", L"Palworld Reborn", MB_ICONWARNING | MB_OK);
        return;
    }
    if (op != OP_LAUNCHER && IsGameRunning())
    {
        MessageBoxW(g_hwnd, L"Palworld запущен — закрой игру и повтори.", L"Palworld Reborn", MB_ICONWARNING | MB_OK);
        return;
    }
    if (op != OP_LAUNCHER && !GameDirWritable(g_gameDir) && !elevated && !IsUserAnAdmin())
    {
        // перезапуск от администратора: сначала объясняем, что окно закроется и появится UAC
        std::wstring args = L"/elevated ";
        args += resumeMods ? L"/autoupdate " : (op == OP_UPDATE) ? L"/update " : (op == OP_ONLINE) ? L"/online " : (op == OP_CLEAN) ? L"/clean " : (op == OP_UNINSTALL) ? L"/uninstall " : L"/install ";
        args += L"/game \"" + g_gameDir + L"\"";
        MessageBoxW(g_hwnd,
            L"Для записи в папку игры нужны права администратора.\n\nСейчас появится окно UAC — нажми «Да». Лаунчер закроется и откроется заново.",
            L"Palworld Reborn — права администратора", MB_ICONINFORMATION | MB_OK);
        SHELLEXECUTEINFOW sei{}; sei.cbSize = sizeof(sei);
        auto launcherPath=ExePath();
        sei.lpVerb = L"runas"; sei.lpFile = launcherPath.c_str(); sei.lpParameters = args.c_str(); sei.nShow = SW_SHOWNORMAL;
        if (ShellExecuteExW(&sei)) { PostMessageW(g_hwnd, WM_CLOSE, 0, 0); return; }
        if (GetLastError() == ERROR_CANCELLED)
            MessageBoxW(g_hwnd, L"Запрос прав администратора отменён.", L"Palworld Reborn", MB_ICONWARNING | MB_OK);
        else
            MessageBoxW(g_hwnd, L"Не удалось запросить права администратора.\nЗапусти PWE_Setup.exe от имени администратора.", L"Palworld Reborn", MB_ICONERROR | MB_OK);
        return;
    }
    if (g_worker.joinable()) g_worker.join();     // предыдущая операция уже завершилась (WM_APP_DONE отправлен последним действием)
    SetRunMode(0);
    g_closeAfterCancel = false;
    measure(0,0,0,0,L"");resetRate();deadline=0;
    g_state = 1;
    g_lastOp = op;
    g_status = (op == OP_UNINSTALL) ? L"Удаляю модпак…" : (op == OP_CLEAN) ? L"Чищу папку игры…" : (op == OP_UPDATE) ? L"Обновляю модпак с GitHub…" : (op == OP_ONLINE) ? L"Устанавливаю модпак из интернета…" : (op == OP_LAUNCHER) ? L"Скачиваю новую версию лаунчера…" : L"Устанавливаю модпак…";
    g_done = 0; g_total = 0;
    g_progInfo.clear();
    g_lastMsg.clear();
    { std::lock_guard<std::mutex> lk(g_logMx); g_logLines.clear(); }
    g_logStarted = false;
    InvalidateRect(g_hwnd, nullptr, FALSE);
    SetTimer(g_hwnd, 1, 33, nullptr);

    HWND hwnd = g_hwnd;
    std::wstring root = g_exeDir, payload = JoinPath(g_exeDir, L"payload"), game = g_gameDir;
    g_worker = std::thread([hwnd, op, root, payload, game, resumeMods]()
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
        else if (op == OP_UPDATE) res = DoUpdate(root, game, rep, false, !resumeMods);
        else if (op == OP_ONLINE) res = DoOnlineInstall(root, game, rep);
        else if (op == OP_LAUNCHER) res = DoLauncherUpdate(root, game, rep);
        else res = DoInstall(root, payload, game, rep);
        if (!g_quiet)
        {
            auto* m = new WorkerResult(res);
            PostMessageW(hwnd, WM_APP_DONE, 0, (LPARAM)m);
        }
    });
}

static UpdateCheck pendingCheck;
static void StartCheck()
{
    if (g_checking.exchange(true)) return;
    checkStop=false;
    if (g_hwnd) SetTimer(g_hwnd, 1, 50, nullptr);
    if (g_checkThread.joinable()) g_checkThread.join();
    std::wstring game = g_gameDir;
    HWND hwnd = g_hwnd;
    g_checkThread = std::thread([game, hwnd]()
    {
        UpdateCheck u = DoCheck(game);
        u.done = true;
        pendingCheck = std::move(u);
        if (hwnd) PostMessageW(hwnd, WM_APP_UPD, 0, 0);
    });
}

#include "settings_actions.h"
static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    static ULONGLONG lastInput=0;
    if(msg!=WM_TIMER&&msg!=WM_PAINT&&msg!=WM_ERASEBKGND&&msg!=WM_NCHITTEST&&msg!=WM_SETCURSOR)lastInput=GetTickCount64();
    switch (msg)
    {
    case WM_UTILITY:
        if(utility.joinable())utility.join();
        doing=false;
        if(utilityKind==TEST_NET)network=utilityResult;
        else {
            feedback=utilityResult;
            if(utilityKind==VERIFY)repairAvailable=mismatches>0;
        }
        diagnosticAt=NowStamp(false);
        Log(L"Диагностика: "+utilityResult);
        InvalidateRect(hwnd,nullptr,FALSE);return 0;
    case WM_CREATE:
        g_hwnd = hwnd;
        if(live) cadence(hwnd);
        return 0;
    case WM_POWERBROADCAST:
        if(wp==PBT_APMRESUMEAUTOMATIC||wp==PBT_APMRESUMESUSPEND){
            nextClock=0;
            InvalidateRect(hwnd,nullptr,FALSE);
        }
        return TRUE;
    case WM_SIZE:
        if(live){
            if(wp==SIZE_MINIMIZED)stopFrames(hwnd);
            else cadence(hwnd);
        }
        break;
    case WM_PAINT:
    {
        PAINTSTRUCT ps; BeginPaint(hwnd, &ps);
        if(savedUntil&&GetTickCount64()>=savedUntil)savedUntil=0;
        if(worldNoticeUntil&&GetTickCount64()>=worldNoticeUntil)worldNoticeUntil=0;
        if(!IsIconic(hwnd))PaintWindow(hwnd);
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_ERASEBKGND: return 1;
    case WM_TIMER:
        if(wp==7){
            if(live && !IsIconic(hwnd) && ((moving()&&(prefs.mill||prefs.energy||prefs.sparks||prefs.lights))||doing||g_checking||g_state==1||skyAnimating||requestedPhase()!=attemptedPhase||GetTickCount64()-lastInput<300||(savedUntil&&GetTickCount64()>=savedUntil)||(worldNoticeUntil&&GetTickCount64()>=worldNoticeUntil))) InvalidateRect(hwnd,nullptr,FALSE);
            return 0;
        }
        if (!live && (g_state == 1 || g_checking.load())) InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    case WM_NCHITTEST:
    {
        POINT pt{ GET_X_LPARAM(lp), GET_Y_LPARAM(lp) };
        ScreenToClient(hwnd, &pt);
        RECT rc; GetClientRect(hwnd, &rc);
        Layout L = GetLayout(rc.right, rc.bottom);
        if(live){
            float scale=(std::min)(float(rc.right)/gridW,float(rc.bottom)/gridH);
            return pt.y < (rc.bottom-gridH*scale)/2+90*scale && HitTest(L,pt)<0 ? HTCAPTION : HTCLIENT;
        }
        if (!InRect(L.content, pt.x, pt.y)) return HTTRANSPARENT;
        if (InRect(L.bMin, pt.x, pt.y) || InRect(L.bClose, pt.x, pt.y)) return HTCLIENT;
        if (pt.x > L.side.X + L.side.Width && pt.y < L.content.Y + S(TOPH)) return HTCAPTION;
        if (pt.x <= L.side.X + L.side.Width && pt.y < L.content.Y + S(176)) return HTCAPTION;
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
        if(pressedAction==LIMIT){
            slideValue(pressedAction,logicalX(rc,pt.x));
            InvalidateRect(hwnd,nullptr,FALSE);
        }
        if (h != g_hover) { g_hover = h; InvalidateRect(hwnd, nullptr, FALSE); }
        return 0;
    }
    case WM_MOUSELEAVE:
        g_tracking = false; g_hover = -1; InvalidateRect(hwnd, nullptr, FALSE); return 0;
    case WM_SETCURSOR:
        if (LOWORD(lp) == HTCLIENT && g_hover >= 0) { SetCursor(LoadCursorW(nullptr, IDC_HAND)); return TRUE; }
        break;
    case WM_MOUSEWHEEL:
        if(live && dialogPage()>=0){
            scrollLine=std::clamp(scrollLine-(GET_WHEEL_DELTA_WPARAM(wp)>0?1:-1),0,scrollMax);
            InvalidateRect(hwnd,nullptr,FALSE);return 0;
        }
        break;
    case WM_KEYDOWN:
        if(live && dialogPage()>=0){
            if(lp & (1LL<<30))return 0;
            int p=dialogPage();auto list=choices(p);
            if(wp==VK_UP||wp==VK_DOWN)scrollLine=std::clamp(scrollLine+(wp==VK_UP?-1:1),0,scrollMax);
            if(doing)return 0;
            if(p==2&&(wp==VK_LEFT||wp==VK_RIGHT||wp==VK_UP||wp==VK_DOWN)){
                int step=wp==VK_LEFT||wp==VK_UP?-1:1;
                if(dropdown){
                    int n=optionCount(dropdown);
                    route.focus=OPT0+(route.focus-OPT0+step+n)%n;
                }else if(route.focus==LIMIT){
                    draft.limit=std::clamp(draft.limit+step,0,100);feedback=L"Есть несохранённые изменения";
                }else if(route.focus==PARALLEL||route.focus==RETRIES||route.focus==FPS||route.focus==PHASE){
                    preferenceAction(hwnd,route.focus);
                }else preferenceAction(hwnd,TAB_MAIN+(section+step+4)%4);
                InvalidateRect(hwnd,nullptr,FALSE);return 0;
            }
            if(wp==VK_ESCAPE){
                if(dropdown){route.focus=dropdown;dropdown=0;return 0;}
                if(p==6||p==7||p==8){
                    if(!list.empty()){stopClose=false;pushPage(13,D_BACK);}
                }else if(p==11)PostMessageW(hwnd,WM_CLOSE,0,0);
                else if(p==9){if(g_upd.installed && g_state!=3)home();else if(!g_upd.error)g_state=0;else pushPage(0,D_HOME);}
                else goBack();
            }
            if(wp==VK_TAB&&!list.empty()){
                int n=int(list.size()),i=0;
                while(i<n&&list[i].id!=route.focus)++i;
                bool prev=(GetKeyState(VK_SHIFT)&0x8000)!=0;
                route.focus=list[i==n?(prev?n-1:0):(i+n+(prev?-1:1))%n].id;
            }
            if(wp==VK_RETURN)for(auto c:list)if(c.id==route.focus){
                SendMessageW(hwnd,WM_APP+77,c.id,0);return 0;
            }
            InvalidateRect(hwnd,nullptr,FALSE);return 0;
        }
        if (wp == VK_ESCAPE && g_state != 1) { PostMessageW(hwnd, WM_CLOSE, 0, 0); return 0; }
        break;
    case WM_CAPTURECHANGED:
        pressedAction=-1;
        InvalidateRect(hwnd,nullptr,FALSE);
        return 0;
    case WM_APP+77:
    case WM_LBUTTONUP:
    case WM_LBUTTONDOWN:
    {
        POINT pt{ GET_X_LPARAM(lp), GET_Y_LPARAM(lp) };
        RECT rc; GetClientRect(hwnd, &rc);
        int h = HitTest(GetLayout(rc.right, rc.bottom), pt);
        int page=live?dialogPage():-1;
        if(msg==WM_APP+77){
            h=int(wp);bool valid=false;
            for(auto c:choices(page))if(c.id==h&&route.focus==h)valid=true;
            if(!valid)return 0;
        }else if(msg==WM_LBUTTONUP){
            int original=pressedAction;pressedAction=-1;
            if(GetCapture()==hwnd)ReleaseCapture();
            if(original==LIMIT){slideValue(original,logicalX(rc,pt.x));feedback=L"Есть несохранённые изменения";return 0;}
            if(original<0 || original!=h || page!=pressedPage)return 0;
        }else if(live){
            if(h<0||h==D_PATH){if(dropdown)route.focus=dropdown;dropdown=0;return 0;}
            if(h==LIMIT){route.focus=h;slideValue(h,logicalX(rc,pt.x));}
            pressedPage=page;pressedAction=g_hover=h;SetCapture(hwnd);
            InvalidateRect(hwnd,nullptr,FALSE);return 0;
        }
        if(live && h!=BTN_MIN && h!=BTN_CLOSE){
            if(preferenceAction(hwnd,h))return 0;
            if(h==FORGE||h==ADVANCED){pushPage(h==FORGE?2:0);return 0;}
            if(h==D_HOME){home();return 0;}
            if(h==D_BACK){goBack();stopClose=false;return 0;}
            if(h==D_LOG||h==D_SETTINGS||h==D_REMOVE||h==D_CLEAN){
                route.focus=h;
                pushPage(h==D_LOG?1:h==D_SETTINGS?2:h==D_REMOVE?3:4,D_BACK);return 0;
            }
            if(h==D_STOP){stopClose=false;pushPage(13,D_BACK);return 0;}
            if(h==D_ABORT && page==13){
                home();
                if(g_state==1 && CanControlRun()){g_closeAfterCancel=stopClose;SetRunMode(2);}
                else if(g_checking.load())checkStop=true;
                stopClose=false;return 0;
            }
            if(h==D_ACCEPT && (page==3||page==4)){
                home();StartWorker(page==3?OP_UNINSTALL:OP_CLEAN,false);return 0;
            }
            if(h==MILL||h==D_CHECK||h==D_RETRY){
                home();g_state=0;showResult=true;StartCheck();return 0;
            }
            if(h==BTN_UPDATE||h==BTN_UPDATE_LAUNCHER){pushPage(5);return 0;}
            if(h==D_APPLY&&page==5){
                int op=PrimaryBtnId();if(!PrimaryEnabled())return 0;
                home();
                if(op==BTN_INSTALL)h=BTN_INSTALL;
                else if(op==BTN_UPDATE||op==BTN_UPDATE_LAUNCHER){
                    StartWorker(op==BTN_UPDATE?OP_UPDATE:OP_LAUNCHER,false);return 0;
                }else return 0;
            }
            if(h==BTN_PLAY&&page==10)home();
        }
        if (h == BTN_MIN) { ShowWindow(hwnd, SW_MINIMIZE); return 0; }
        if (h == BTN_CLOSE) { PostMessageW(hwnd, WM_CLOSE, 0, 0); return 0; }
        if (h == BTN_NAV0 || h == BTN_NAV1 || h == BTN_NAV2) { g_page = h - BTN_NAV0; g_hover = -1; InvalidateRect(hwnd, nullptr, FALSE); return 0; }
        if (h == BTN_GITHUB)
        {
            ShellExecuteW(nullptr, L"open", L"https://github.com/1lyqich/PalworldExtended", nullptr, nullptr, SW_SHOWNORMAL);
            return 0;
        }
        if (h == BTN_OPENLOG)
        {
            if (FileExistsL(g_logPath)) ShellExecuteW(nullptr, L"open", g_logPath.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
            else if (!g_exeDir.empty()) ShellExecuteW(nullptr, L"open", g_exeDir.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
            return 0;
        }
        if (g_state == 1)
        {
            if (h == BTN_PAUSE && CanControlRun())
            {
                int rm = g_runMode.load();
                if (rm == 2) return 0;                       // уже отменяем
                if (rm == 1) {resetRate();SetRunMode(0);}                  // продолжить
                else
                {
                    SetRunMode(1);                           // пауза
                    for (auto& s : g_streamSpeed) s.store(0);
                }
                InvalidateRect(hwnd, nullptr, FALSE);
                return 0;
            }
            if (h == BTN_CANCEL && CanControlRun())
            {
                if (g_runMode.load() != 2 && MessageBoxW(hwnd,
                    L"Отменить операцию?\nУже скачанные файлы останутся на месте — при следующем запуске установка продолжится.",
                    L"Palworld Reborn — отмена", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON2) == IDYES)
                {
                    SetRunMode(2);
                    InvalidateRect(hwnd, nullptr, FALSE);
                }
                return 0;
            }
            return 0;
        }
        if (h == BTN_OPEN)
        {
            if (!g_gameDir.empty()) ShellExecuteW(nullptr, L"open", g_gameDir.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
            return 0;
        }
        if (h == BTN_BROWSE)
        {
            std::wstring d = BrowseFolder(hwnd, g_gameDir);
            if (!d.empty())
            {
                if (LooksLikeGameDir(d)) { home();prefs.game=g_gameDir=d;persist(hwnd); g_status = L"Готов к установке"; g_state = 0; g_lastMsg.clear(); }
                else MessageBoxW(hwnd, L"В этой папке нет Palworld.", L"Palworld Reborn", MB_ICONWARNING | MB_OK);
            }
            InvalidateRect(hwnd, nullptr, FALSE);
            if (!g_gameDir.empty() && (!live || route.page==-1)) StartCheck();
        }
        else if (h == BTN_PLAY) PlayViaSteam(hwnd);
        else if (h == BTN_INSTALL)
        {
            std::wstring payload = JoinPath(g_exeDir, L"payload");
            bool havePayload = FileExistsL(JoinPath(payload, L"Pal\\Binaries\\Win64\\ue4ss\\UE4SS.dll"));
            if (!havePayload)
            {
                int r = MessageBoxW(hwnd,
                    L"Установить модпак из интернета? (~1.3 ГБ)",
                    L"Palworld Reborn — установка", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON1);
                if (r == IDYES) StartWorker(OP_ONLINE, false);
                return 0;
            }
            StartWorker(OP_INSTALL, false);
        }
        else if (h == BTN_UNINSTALL)
        {
            int r = MessageBoxW(hwnd, L"Удалить модпак из папки игры?", L"Palworld Reborn — удаление", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON2);
            if (r == IDYES) StartWorker(OP_UNINSTALL, false);
        }
        else if (h == BTN_CLEAN)
        {
            int r = MessageBoxW(hwnd,
                L"Удалить все моды из папки игры?\nИгра вернётся к ванильному состоянию, сохранения не тронутся.",
                L"Palworld Reborn — очистка игры", MB_ICONWARNING | MB_YESNO | MB_DEFBUTTON2);
            if (r == IDYES) StartWorker(OP_CLEAN, false);
        }
        else if (h == BTN_UPDATE)
        {
            if (g_checking.load()) return 0;
            if (g_upd.done && !g_upd.error && g_upd.modAvailable)
            {
                std::wstring msg = L"Обновить сборку модов до v" + g_upd.version + L"?";
                if (g_upd.modFiles > 0) msg += L"\nФайлов: " + std::to_wstring(g_upd.modFiles) + L", " + FmtSize(g_upd.modBytes) + L".";
                if (MessageBoxW(hwnd, msg.c_str(), L"Palworld Reborn — обновление сборки", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON1) == IDYES)
                    StartWorker(OP_UPDATE, false);
            }
            else StartCheck();
            return 0;
        }
        else if (h == BTN_UPDATE_LAUNCHER)
        {
            if (g_checking.load()) return 0;
            if (g_upd.done && !g_upd.error && g_upd.launcherAvailable)
            {
                std::wstring msg = L"Обновить лаунчер до v" + g_upd.launcherVersion + L"?";
                if (g_upd.launcherSize > 0) msg += L"\nРазмер: " + FmtSize(g_upd.launcherSize) + L".";
                if (g_upd.modAvailable && g_upd.modFiles > 0)
                    msg += L"\n\nСначала обновится лаунчер, а затем новая версия сама докачает файлы сборки до v" + g_upd.version + L":\n" + std::to_wstring(g_upd.modFiles) + L" файлов, " + FmtSize(g_upd.modBytes) + L".\nЛаунчер закроется и откроется заново уже новой версии.";
                else
                    msg += L"\n\nСборка модов уже актуальна — лаунчер обновится и откроется заново.";
                if (MessageBoxW(hwnd, msg.c_str(), L"Palworld Reborn — обновление", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON1) == IDYES)
                    StartWorker(OP_LAUNCHER, false);
            }
            else StartCheck();
            return 0;
        }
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
            if(!live)InvalidateRect(hwnd, nullptr, FALSE);
        }
        return 0;
    }
    case WM_APP_UPD:
        if(g_checkThread.joinable())g_checkThread.join();
        g_upd=std::move(pendingCheck);
        if(checkStop.exchange(false)){g_upd.error=true;g_upd.err=L"Проверка остановлена.";}
        g_checking=false;
        if(g_upd.error)Log(L"Проверка: "+g_upd.err);
        else Log(L"Проверка завершена. Версия "+g_upd.version+L", файлов к загрузке: "+std::to_wstring(g_upd.files));
        if(live && g_state!=1){
            if(route.page==13){home();stopClose=false;}
            if(showResult && g_upd.error && g_upd.installed && g_state!=3)navigate(9);
            if(showResult && !g_upd.error && g_state!=3 && !g_gameDir.empty()){
                int action=PrimaryBtnId();
                if(action==BTN_PLAY)navigate(10);
                else if(action>=0)navigate(5);
            }
            showResult=false;
        }
        if (g_state != 1) KillTimer(hwnd, 1);
        InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    case WM_APP_DONE:
    {
        if(live){home();stopClose=false;}
        auto* r = (WorkerResult*)lp;
        KillTimer(hwnd, 1);
        SetRunMode(0);
        if (r)
        {
            if (r->cancelled)
            {
                // отменено пользователем: без модального окна, возвращаемся в исходное состояние
                g_state = 0;
                g_status = L"Готов к установке";
                g_lastMsg.clear();
                g_done = 0; g_total = 0;
                g_progInfo.clear();
                delete r;
                InvalidateRect(hwnd, nullptr, FALSE);
                if (g_closeAfterCancel) { g_closeAfterCancel = false; DestroyWindow(hwnd); return 0; }
                StartCheck();
                return 0;
            }
            g_state = r->ok ? 2 : 3;
            g_status = r->title;
            g_lastMsg = r->msg;
            g_done = 0; g_total = 0;
            g_progInfo.clear();
            InvalidateRect(hwnd, nullptr, FALSE);
            if(live && r->ok && g_lastOp!=OP_CLEAN && g_lastOp!=OP_UNINSTALL)showResult=true;
            if(!live || (r->ok && (g_lastOp==OP_CLEAN || g_lastOp==OP_UNINSTALL))) MessageBoxW(hwnd, r->msg.c_str(), (L"Palworld Reborn — " + r->title).c_str(), (r->ok ? MB_ICONINFORMATION : MB_ICONERROR) | MB_OK);
            bool relaunch = r->ok && g_pendingLauncherUpdate;
            delete r;
            if (relaunch)
            {
                // новая версия лаунчера применится при выходе; перезапускаемся уже с ней
                // и сразу продолжаем обновление файлов сборки (/autoupdate): лаунчер всегда обновляется первым.
                DestroyWindow(hwnd);
                return 0;
            }
        }
        if (g_closeAfterCancel) { g_closeAfterCancel = false; DestroyWindow(hwnd); return 0; }
        StartCheck();
        return 0;
    }
    case WM_CLOSE:
        if(live && g_state==1 && CanControlRun() && g_runMode.load()!=2){
            if(route.page!=13)pushPage(13,D_BACK);
            stopClose=true;return 0;
        }
        if (g_state == 1)
        {
            // во время работы крестик предлагает отменить операцию и закрыть лаунчер
            if (CanControlRun() && g_runMode.load() != 2 &&
                MessageBoxW(hwnd, L"Идёт операция. Отменить её и закрыть лаунчер?\nУже скачанные файлы останутся на месте.",
                    L"Palworld Reborn", MB_ICONQUESTION | MB_YESNO | MB_DEFBUTTON2) == IDYES)
            {
                g_closeAfterCancel = true;
                SetRunMode(2);
                InvalidateRect(hwnd, nullptr, FALSE);
            }
            return 0;
        }
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        stopFrames(hwnd);
        paintSurface.reset();
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

// ------------------------------------------------------------------ точка входа
struct Args
{
    bool install = false, uninstall = false, clean = false, update = false, online = false, launcher = false, check = false, quiet = false, elevated = false, autoupdate = false;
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
        else if (s == L"/launcher" || s == L"--launcher") a.launcher = true;
        else if (s == L"/check" || s == L"--check") a.check = true;
        else if (s == L"/autoupdate" || s == L"--autoupdate") a.autoupdate = true;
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

    dataRoot=storeDir();
    if (a.quiet)
    {
        winrt::init_apartment();
        preferenceFile(false);
        rateLimit=prefs.limit;retryCount=prefs.retries;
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
            char cb[640];
            snprintf(cb, sizeof(cb), "CHECK available=%d version=%s files=%d bytes=%lld launcher=%d mods=%d modfiles=%d modbytes=%lld installed=%d lver=%s lsize=%lld lavail=%d",
                u.available ? 1 : 0, WideToUtf8(u.version).c_str(), u.files, u.bytes, u.launcherNew ? 1 : 0,
                u.modAvailable ? 1 : 0, u.modFiles, u.modBytes, u.installed ? 1 : 0,
                WideToUtf8(u.launcherVersion).c_str(), u.launcherSize, u.launcherAvailable ? 1 : 0);
            OutLine(cb);
            return 0;
        }
        if (a.launcher)
        {
            r = DoLauncherUpdate(g_exeDir, a.game, rep);
        }
        else if (a.update || a.autoupdate)
        {
            r = DoUpdate(g_exeDir, a.game, rep);
        }
        else if (a.online)
        {
            r = DoOnlineInstall(g_exeDir, a.game, rep);
        }
        else if (a.clean) r = DoClean(g_exeDir, a.game, rep);
        else if (a.uninstall) r = DoUninstall(g_exeDir, a.game, rep);
        else r = DoInstall(g_exeDir, payload, a.game, rep);
        bool replacing=r.ok && g_pendingLauncherUpdate;
        if(replacing && ApplyPendingLauncherUpdate(false)){
            r.title=L"Лаунчер обновлён";
            r.msg=L"Новая версия установлена. Автозапуск в тихом режиме отключён.";
        }else if(replacing)
            r={false,false,L"Ошибка замены лаунчера",L"Подробности в журнале установки."};
        OutLine(r.ok ? "RESULT OK" : "RESULT FAIL");
        OutLine(WideToUtf8(r.title + L"\n" + r.msg));
        return r.ok ? 0 : 1;
    }

    // GUI
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    GdiplusStartupInput gi; ULONG_PTR gtok = 0;
    GdiplusStartup(&gtok, &gi, nullptr);
    live=loadScene();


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

    dataRoot=storeDir();
    if(!preferenceFile(false))Log(L"Предупреждение: ошибка чтения launcher.json, применены стандартные параметры.");
    rateLimit=prefs.limit;retryCount=prefs.retries;
    if((a.autoupdate || a.elevated) && !a.game.empty()){
        // Do not redirect an interrupted update to another Steam library.
        g_gameDir=CleanPath(a.game);
        if(!LooksLikeGameDir(g_gameDir)){
            Log(L"Автообновление остановлено: исходная папка игры недоступна.");
            g_gameDir.clear();
        }
    }else g_gameDir = FindPalworld(a.game.empty()?prefs.game:a.game);
    if(!dataRoot.empty()&&!FileExistsL(JoinPath(dataRoot,L"launcher.json"))){
        prefs.game=g_gameDir;preferenceFile(true);
    }
    if (a.launcher) g_autoOp = OP_LAUNCHER;
    else if (a.update || a.autoupdate) g_autoOp = OP_UPDATE;
    else if (a.online) g_autoOp = OP_ONLINE;
    else if (a.clean) g_autoOp = OP_CLEAN;
    else if (a.uninstall) g_autoOp = OP_UNINSTALL;
    else g_autoOp = OP_INSTALL;
    if ((a.install || a.uninstall || a.clean || a.update || a.online || a.launcher || a.autoupdate) && !g_gameDir.empty()) g_autoStart = true;
    if (a.autoupdate && g_autoStart) Log(L"Автопродолжение после обновления лаунчера: сразу обновляю файлы сборки.");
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
    if(live){
        RECT work{};SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0);
        if(work.right>work.left)W=(std::min)(W,(std::min)(int(work.right-work.left),int((work.bottom-work.top)*float(gridW)/gridH)));
        H=int(W*float(gridH)/gridW+.5f);
    }
    int sx = (GetSystemMetrics(SM_CXSCREEN) - W) / 2, sy = (GetSystemMetrics(SM_CYSCREEN) - H) / 2;
    HWND hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_APPWINDOW, kClassName, L"Palworld Reborn", WS_POPUP, sx, sy, W, H, nullptr, nullptr, hInst, nullptr);
    if (!hwnd) return 1;
    PaintWindow(hwnd);
    ShowWindow(hwnd, SW_SHOW);
    UpdateWindow(hwnd);

    if(prefs.startup && !g_autoStart)StartCheck();
    else {
        ReadInstalledForOfflinePlay(g_upd,g_gameDir);
        g_upd.done=true;
        g_upd.modAvailable=!g_upd.installed;
        InvalidateRect(hwnd,nullptr,FALSE);
    }
    if (g_autoStart)
    {
        // запуск от администратора после UAC: сразу начинаем операцию
        PostMessageW(hwnd, WM_APP + 3, 0, 0);
    }

    MSG msg;
    if(live){
        frameClock=CreateWaitableTimerExW(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,TIMER_MODIFY_STATE|SYNCHRONIZE);
        cadence(hwnd);
    }
    while (nextMessage(hwnd,msg))
    {
        if (msg.message == WM_APP + 3)
        {
            StartWorker(g_autoOp, a.elevated, a.autoupdate && g_autoOp==OP_UPDATE);
            continue;
        }
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    if(frameClock){CloseHandle(frameClock);frameClock=nullptr;}
    finishUtility=true;if(utility.joinable())utility.join();
    if (g_worker.joinable()) g_worker.join();
    if (g_checkThread.joinable()) g_checkThread.join();
    bool applied=ApplyPendingLauncherUpdate(true);
    if (g_iconBmp) { delete g_iconBmp; g_iconBmp = nullptr; }
    releaseScene();
    GdiplusShutdown(gtok);
    CoUninitialize();
    return applied?0:1;
}
