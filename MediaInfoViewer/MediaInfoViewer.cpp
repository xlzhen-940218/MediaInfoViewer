#ifndef UNICODE
#define UNICODE
#endif

#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <string>
#include <vector>
#include <iostream>
#include <iomanip>
#include <sstream>
#include <thread>
#include "resource.h"

#pragma comment(linker,"/manifestdependency:\"type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
#pragma comment(lib, "comctl32.lib")

#define IDM_COPY_ITEMS 1001
#define TIMER_RESTORE_TITLE 1 // Define timer ID
#define WM_APP_ADD_ITEM (WM_APP + 1)

struct MediaInfo {
	std::wstring fileName;
	std::wstring type;
	std::wstring codec;
	std::wstring duration;
	std::wstring resOrSample;
	std::wstring fpsOrCh;
	std::wstring bitRate;
};

HWND hListView;
const wchar_t* DEFAULT_TITLE = L"Media Info Viewer (Supports Multi-select Copy & Smart M3U8 Skip)";

// Execute command line and get stdout output
std::wstring ExecCmd(std::wstring cmd) {
	HANDLE hRead, hWrite;
	SECURITY_ATTRIBUTES sa = { sizeof(SECURITY_ATTRIBUTES), NULL, TRUE };
	if (!CreatePipe(&hRead, &hWrite, &sa, 0)) return L"";

	STARTUPINFOW si = { sizeof(STARTUPINFOW) };
	si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
	si.hStdOutput = hWrite;
	si.hStdError = hWrite;
	si.wShowWindow = SW_HIDE;

	PROCESS_INFORMATION pi = { 0 };
	if (CreateProcessW(NULL, &cmd[0], NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) {
		CloseHandle(hWrite);
		std::string result;
		char buffer[512];
		DWORD read;
		while (ReadFile(hRead, buffer, sizeof(buffer) - 1, &read, NULL) && read != 0) {
			buffer[read] = '\0';
			result += buffer;
		}
		CloseHandle(hRead);
		CloseHandle(pi.hProcess);
		CloseHandle(pi.hThread);

		if (result.empty()) return L"";
		int len = MultiByteToWideChar(CP_UTF8, 0, result.c_str(), -1, NULL, 0);
		std::wstring wres(len, 0);
		MultiByteToWideChar(CP_UTF8, 0, result.c_str(), -1, &wres[0], len);
		return wres;
	}
	CloseHandle(hWrite);
	CloseHandle(hRead);
	return L"";
}

std::wstring GetValue(const std::wstring& text, const std::wstring& key) {
	size_t pos = text.find(key + L"=");
	if (pos == std::wstring::npos) return L"-";
	pos += key.length() + 1;
	bool isQuote = (text[pos] == L'"');
	if (isQuote) pos++;
	size_t endPos = text.find(isQuote ? L"\"" : L"\n", pos);
	if (endPos == std::wstring::npos) endPos = text.length();
	return text.substr(pos, endPos - pos);
}

std::wstring FormatDuration(const std::wstring& secStr) {
	if (secStr == L"-") return L"-";
	if (secStr == L"N/A") return L"N/A";
	double totalSeconds = std::stod(secStr);

	int h = totalSeconds / 3600;
	int m = ((int)totalSeconds % 3600) / 60;
	int s = (int)totalSeconds % 60;
	// Extract fractional part and convert to milliseconds (rounded)
	int ms = (int)((totalSeconds - (int)totalSeconds) * 1000);

	wchar_t buf[64];
	// Format as HH:MM:SS.mmm
	swprintf_s(buf, L"%02d:%02d:%02d.%03d", h, m, s, ms);
	return buf;
}

std::wstring FormatFps(const std::wstring& fpsStr) {
	if (fpsStr == L"-") return L"-";
	size_t slash = fpsStr.find(L'/');
	if (slash != std::wstring::npos) {
		double num = std::stod(fpsStr.substr(0, slash));
		double den = std::stod(fpsStr.substr(slash + 1));
		if (den != 0) {
			wchar_t buf[32];
			swprintf_s(buf, L"%.2f fps", num / den);
			return buf;
		}
	}
	return fpsStr + L" fps";
}

std::wstring GetLowerExtension(const std::wstring& fileName) {
	size_t dot = fileName.find_last_of(L'.');
	if (dot == std::wstring::npos) return L"";
	std::wstring ext = fileName.substr(dot);
	for (auto& c : ext) c = towlower(c);
	return ext;
}

// Copy selected items and notify in the title bar
void CopyAndNotify(HWND hwnd) {
	std::wstring clipText;
	int iPos = ListView_GetNextItem(hListView, -1, LVNI_SELECTED);

	while (iPos != -1) {
		for (int col = 0; col < 7; ++col) {
			wchar_t buf[256] = { 0 };
			ListView_GetItemText(hListView, iPos, col, buf, 256);
			clipText += buf;
			if (col < 6) clipText += L"\t";
		}
		clipText += L"\r\n";
		iPos = ListView_GetNextItem(hListView, iPos, LVNI_SELECTED);
	}

	if (clipText.empty()) return;

	if (OpenClipboard(NULL)) {
		EmptyClipboard();
		size_t size = (clipText.length() + 1) * sizeof(wchar_t);
		HGLOBAL hMem = GlobalAlloc(GMEM_MOVEABLE, size);
		if (hMem) {
			memcpy(GlobalLock(hMem), clipText.c_str(), size);
			GlobalUnlock(hMem);
			SetClipboardData(CF_UNICODETEXT, hMem);

			// After successful copy, modify the title bar prompt and set a timer to restore after 1.5 seconds
			SetWindowTextW(hwnd, L"✅ Successfully copied to clipboard!");
			SetTimer(hwnd, TIMER_RESTORE_TITLE, 1500, NULL);
		}
		CloseClipboard();
	}
}

void AnalyzeFileAndNotify(HWND hwnd, const std::wstring& fullPath, const std::wstring& fileName) {
	std::wstring cmd = L"ffprobe -v quiet -print_format flat -show_format -show_streams \"" + fullPath + L"\"";
	std::wstring output = ExecCmd(cmd);

	if (output.empty()) return;

	bool hasVideo = output.find(L"codec_type=\"video\"") != std::wstring::npos;
	bool hasAudio = output.find(L"codec_type=\"audio\"") != std::wstring::npos;

	if (!hasVideo && !hasAudio) return;

	MediaInfo* info = new MediaInfo();
	info->fileName = fileName;
	info->duration = FormatDuration(GetValue(output, L"format.duration"));
	std::wstring bitRateStr = GetValue(output, L"format.bit_rate");
	if (bitRateStr == L"N/A") 
	{
		info->bitRate = L"N/A";
	}
	else 
	{
		info->bitRate = bitRateStr != L"-" ? std::to_wstring(std::stoi(bitRateStr) / 1000) + L" kbps" : L"-";
	}

	if (hasVideo) {
		info->type = L"Video";
		info->codec = GetValue(output, L"streams.stream.0.codec_name");
		std::wstring w = GetValue(output, L"streams.stream.0.width");
		std::wstring h = GetValue(output, L"streams.stream.0.height");
		if (w != L"-" && h != L"-") info->resOrSample = w + L" x " + h;
		else info->resOrSample = L"-";

		std::wstring fpsStr = GetValue(output, L"streams.stream.0.avg_frame_rate");
		if (fpsStr == L"-" || fpsStr == L"0/0") {
			fpsStr = GetValue(output, L"streams.stream.0.r_frame_rate");
		}
		info->fpsOrCh = FormatFps(fpsStr);
	}
	else if (hasAudio) {
		info->type = L"Audio";
		info->codec = GetValue(output, L"streams.stream.0.codec_name");
		info->resOrSample = GetValue(output, L"streams.stream.0.sample_rate") + L" Hz";
		info->fpsOrCh = GetValue(output, L"streams.stream.0.channels") + L" ch";
	}

	PostMessage(hwnd, WM_APP_ADD_ITEM, 0, (LPARAM)info);
}

void LoadDirectoryAsync(HWND hwnd, const std::wstring& dirPath) {
	std::wstring baseDir = dirPath;
	if (baseDir.back() != L'\\' && baseDir.back() != L'/') {
		baseDir += L"\\";
	}

	WIN32_FIND_DATAW findData;
	HANDLE hFind = FindFirstFileW((baseDir + L"*.*").c_str(), &findData);
	if (hFind == INVALID_HANDLE_VALUE) return;

	std::vector<std::wstring> files;
	bool hasM3u8 = false;

	do {
		if (findData.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) continue;
		std::wstring fileName = findData.cFileName;
		files.push_back(fileName);
		if (GetLowerExtension(fileName) == L".m3u8") hasM3u8 = true;
	} while (FindNextFileW(hFind, &findData));
	FindClose(hFind);

	for (const auto& fileName : files) {
		if (hasM3u8 && GetLowerExtension(fileName) == L".ts") continue;
		AnalyzeFileAndNotify(hwnd, baseDir + fileName, fileName);
	}
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
	switch (msg) {
	case WM_APP_ADD_ITEM: {
		MediaInfo* info = (MediaInfo*)lParam;
		if (info) {
			int rowIndex = ListView_GetItemCount(hListView);
			LVITEMW lvi = { 0 };
			lvi.mask = LVIF_TEXT;
			lvi.iItem = rowIndex;
			lvi.iSubItem = 0;
			lvi.pszText = (LPWSTR)info->fileName.c_str();
			ListView_InsertItem(hListView, &lvi);

			std::vector<std::wstring> cols = { info->type, info->codec, info->duration, info->resOrSample, info->fpsOrCh, info->bitRate };
			for (size_t i = 0; i < cols.size(); ++i) {
				ListView_SetItemText(hListView, rowIndex, i + 1, (LPWSTR)cols[i].c_str());
			}
			delete info;
		}
		break;
	}
	case WM_CREATE: {
		hListView = CreateWindowExW(0, WC_LISTVIEWW, L"",
			WS_CHILD | WS_VISIBLE | LVS_REPORT,
			0, 0, 0, 0, hwnd, NULL, GetModuleHandle(NULL), NULL);
		ListView_SetExtendedListViewStyle(hListView, LVS_EX_FULLROWSELECT | LVS_EX_GRIDLINES);

		std::vector<std::wstring> headers = { L"File Name", L"Type", L"Codec", L"Duration", L"Resolution/Sample Rate", L"FPS/Channels", L"Bitrate" };
		int widths[] = { 200, 80, 80, 100, 150, 100, 100 };
		LVCOLUMNW lvc = { 0 };
		lvc.mask = LVCF_TEXT | LVCF_WIDTH | LVCF_SUBITEM;
		for (size_t i = 0; i < headers.size(); ++i) {
			lvc.iSubItem = i;
			lvc.cx = widths[i];
			lvc.pszText = (LPWSTR)headers[i].c_str();
			ListView_InsertColumn(hListView, i, &lvc);
		}

		DragAcceptFiles(hwnd, TRUE);
		std::thread([hwnd]() { LoadDirectoryAsync(hwnd, L"."); }).detach();
		break;
	}
	case WM_TIMER: {
		// Timer expired, restore the original window title and destroy the timer
		if (wParam == TIMER_RESTORE_TITLE) {
			KillTimer(hwnd, TIMER_RESTORE_TITLE);
			SetWindowTextW(hwnd, DEFAULT_TITLE);
		}
		break;
	}
	case WM_CONTEXTMENU: {
		if ((HWND)wParam == hListView) {
			if (ListView_GetNextItem(hListView, -1, LVNI_SELECTED) == -1) break;
			int xPos = LOWORD(lParam);
			int yPos = HIWORD(lParam);
			if (xPos == -1 && yPos == -1) {
				POINT pt; GetCursorPos(&pt);
				xPos = pt.x; yPos = pt.y;
			}
			HMENU hMenu = CreatePopupMenu();
			AppendMenuW(hMenu, MF_STRING, IDM_COPY_ITEMS, L"Copy");
			int cmd = TrackPopupMenu(hMenu, TPM_RETURNCMD | TPM_NONOTIFY, xPos, yPos, 0, hwnd, NULL);
			DestroyMenu(hMenu);

			if (cmd == IDM_COPY_ITEMS) CopyAndNotify(hwnd);
		}
		break;
	}
	case WM_NOTIFY: {
		LPNMHDR lpnmh = (LPNMHDR)lParam;
		if (lpnmh->hwndFrom == hListView && lpnmh->code == LVN_KEYDOWN) {
			LPNMLVKEYDOWN pnkd = (LPNMLVKEYDOWN)lParam;
			if (pnkd->wVKey == 'C' && (GetKeyState(VK_CONTROL) & 0x8000)) {
				// Use non-blocking title bar notification to avoid MessageBox overwriting clipboard issue
				CopyAndNotify(hwnd);
			}
		}
		break;
	}
	case WM_DROPFILES: {
		HDROP hDrop = (HDROP)wParam;
		UINT fileCount = DragQueryFileW(hDrop, 0xFFFFFFFF, NULL, 0);
		ListView_DeleteAllItems(hListView);

		std::vector<std::wstring> droppedFiles;
		for (UINT i = 0; i < fileCount; ++i) {
			wchar_t path[MAX_PATH];
			if (DragQueryFileW(hDrop, i, path, MAX_PATH)) {
				droppedFiles.push_back(path);
			}
		}
		DragFinish(hDrop);

		std::thread([hwnd, droppedFiles]() {
			bool hasM3u8 = false;
			std::vector<std::wstring> individualFiles;

			for (const auto& path : droppedFiles) {
				DWORD attr = GetFileAttributesW(path.c_str());
				if (attr != INVALID_FILE_ATTRIBUTES) {
					if (attr & FILE_ATTRIBUTE_DIRECTORY) {
						LoadDirectoryAsync(hwnd, path);
					}
					else {
						individualFiles.push_back(path);
						if (GetLowerExtension(path) == L".m3u8") hasM3u8 = true;
					}
				}
			}

			for (const auto& wpath : individualFiles) {
				if (hasM3u8 && GetLowerExtension(wpath) == L".ts") continue;
				size_t slash = wpath.find_last_of(L"\\/");
				std::wstring name = (slash != std::wstring::npos) ? wpath.substr(slash + 1) : wpath;
				AnalyzeFileAndNotify(hwnd, wpath, name);
			}
			}).detach();
		break;
	}
	case WM_SIZE:
		SetWindowPos(hListView, NULL, 0, 0, LOWORD(lParam), HIWORD(lParam), SWP_NOZORDER);
		break;
	case WM_DESTROY:
		PostQuitMessage(0);
		break;
	default:
		return DefWindowProcW(hwnd, msg, wParam, lParam);
	}
	return 0;
}

int WINAPI wWinMain(HINSTANCE hInstance, HINSTANCE hPrevInstance, PWSTR pCmdLine, int nCmdShow) {
	INITCOMMONCONTROLSEX icex = { sizeof(INITCOMMONCONTROLSEX), ICC_LISTVIEW_CLASSES };
	InitCommonControlsEx(&icex);

	HICON hIconBig = (HICON)LoadImageW(hInstance, MAKEINTRESOURCEW(IDI_APPICON), IMAGE_ICON,
		GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), LR_DEFAULTCOLOR);
	if (!hIconBig) {
		hIconBig = LoadIconW(hInstance, MAKEINTRESOURCEW(IDI_APPICON));
	}

	HICON hIconSm = (HICON)LoadImageW(hInstance, MAKEINTRESOURCEW(IDI_APPICON), IMAGE_ICON,
		GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR);
	if (!hIconSm) {
		hIconSm = hIconBig;
	}

	const wchar_t CLASS_NAME[] = L"MediaAppClass";
	WNDCLASSEXW wc = { 0 };
	wc.cbSize = sizeof(WNDCLASSEXW);
	wc.style = CS_HREDRAW | CS_VREDRAW;
	wc.lpfnWndProc = WndProc;
	wc.hInstance = hInstance;
	wc.lpszClassName = CLASS_NAME;
	wc.hCursor = LoadCursor(NULL, IDC_ARROW);
	wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
	wc.hIcon = hIconBig;
	wc.hIconSm = hIconSm;
	RegisterClassExW(&wc);

	HWND hwnd = CreateWindowExW(
		WS_EX_ACCEPTFILES, CLASS_NAME, DEFAULT_TITLE, WS_OVERLAPPEDWINDOW,
		CW_USEDEFAULT, CW_USEDEFAULT, 850, 450,
		NULL, NULL, hInstance, NULL
	);

	if (hwnd == NULL) return 0;

	SendMessageW(hwnd, WM_SETICON, ICON_BIG, (LPARAM)hIconBig);
	SendMessageW(hwnd, WM_SETICON, ICON_SMALL, (LPARAM)hIconSm);

	ShowWindow(hwnd, nCmdShow);

	MSG msg;
	while (GetMessage(&msg, NULL, 0, 0)) {
		TranslateMessage(&msg);
		DispatchMessage(&msg);
	}
	return 0;
}