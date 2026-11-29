#include <windows.h>
#include <winnetwk.h>
#include <stdio.h>
int main(void)
{
    HANDLE h = NULL; DWORD count = (DWORD)-1, size = 0x4000; BYTE buf[0x4000];
    DWORD r = WNetOpenEnumW(RESOURCE_CONNECTED, 0, 0, NULL, &h);
    printf("WNetOpenEnumW -> %lu handle %p\n", r, h);
    r = WNetEnumResourceW(h, &count, buf, &size);
    printf("WNetEnumResourceW -> %lu count %lu\n", r, count);
    if (h) WNetCloseEnum(h);
    return 0;
}
