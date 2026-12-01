// siem_hub loader - key gated launcher (Windows, console)
// Build: cl /EHsc /std:c++17 loader.cpp winhttp.lib user32.lib /Fe:loader.exe
// Sobe o keygen (node keygen/server.js) e aponta HOST/PORT abaixo.
#include <windows.h>
#include <winhttp.h>
#include <string>
#include <iostream>
#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "user32.lib")

static const wchar_t* HOST = L"127.0.0.1";
static const int PORT = 3000;

static std::wstring widen(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), NULL, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), &w[0], n);
    return w;
}

static std::string httpGet(const std::wstring& host, int port, const std::wstring& path) {
    std::string out;
    HINTERNET s = WinHttpOpen(L"siem-loader/1.0", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, NULL, NULL, 0);
    if (!s) return out;
    HINTERNET c = WinHttpConnect(s, host.c_str(), (INTERNET_PORT)port, 0);
    if (!c) { WinHttpCloseHandle(s); return out; }
    HINTERNET r = WinHttpOpenRequest(c, L"GET", path.c_str(), NULL, NULL, NULL, 0);
    if (!r) { WinHttpCloseHandle(c); WinHttpCloseHandle(s); return out; }
    if (WinHttpSendRequest(r, NULL, 0, NULL, 0, 0, 0) && WinHttpReceiveResponse(r, NULL)) {
        DWORD avail = 0;
        do {
            avail = 0;
            if (!WinHttpQueryDataAvailable(r, &avail) || !avail) break;
            std::string buf(avail, '\0');
            DWORD read = 0;
            if (!WinHttpReadData(r, &buf[0], avail, &read)) break;
            out.append(buf.data(), read);
        } while (avail > 0);
    }
    WinHttpCloseHandle(r);
    WinHttpCloseHandle(c);
    WinHttpCloseHandle(s);
    return out;
}

static void copyClip(const std::string& s) {
    if (OpenClipboard(NULL)) {
        EmptyClipboard();
        HGLOBAL h = GlobalAlloc(GMEM_MOVEABLE, s.size() + 1);
        if (h) {
            memcpy(GlobalLock(h), s.c_str(), s.size() + 1);
            GlobalUnlock(h);
            SetClipboardData(CF_TEXT, h);
        }
        CloseClipboard();
    }
}

int main() {
    SetConsoleTitleA("siem_hub loader");
    std::cout << "==============================\n";
    std::cout << "   siem_hub - external loader\n";
    std::cout << "==============================\n";
    std::cout << "Key: ";
    std::string key;
    std::getline(std::cin, key);
    if (key.empty()) {
        std::cout << "sem key.\n";
        system("pause");
        return 1;
    }

    std::wstring path = L"/api/validate?key=" + widen(key);
    std::string res = httpGet(HOST, PORT, path);

    if (res.find("\"valid\":true") == std::string::npos) {
        std::cout << "\nacesso negado.\n";
        if (res.empty()) std::cout << "(backend offline? rode keygen/server.js)\n";
        else std::cout << "(" << res << ")\n";
        system("pause");
        return 1;
    }

    std::string ls = "loadstring(game:HttpGet(\"https://raw.githubusercontent.com/1nvoice/rivals.lua/main/siem_hub.lua\"))()";
    copyClip(ls);
    std::cout << "\nkey valida. loadstring copiado pro clipboard:\n";
    std::cout << ls << "\n\n";
    std::cout << "cole num executor com Drawing.\n";
    system("pause");
    return 0;
}
