#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "IddController.h"

static void usage(void)
{
    printf("usage: idd_test.exe <command> [args]\n");
    printf("  status                    check whether the IDD device interface exists\n");
    printf("  plug <index> <edid>       plug in monitor (edid 0=Dell EDID, 1=Lenovo EDID)\n");
    printf("  modes <index> <w> <h> <hz> [<w> <h> <hz> ...]  update monitor modes\n");
    printf("  out <index>               plug out monitor\n");
}

int main(int argc, char** argv)
{
    if (argc < 2) { usage(); return 2; }

    if (!strcmp(argv[1], "status")) {
        BOOL created = FALSE;
        if (!IsDeviceCreated(&created)) {
            printf("STATUS ERROR: %s\n", GetLastMsg());
            return 1;
        }
        printf("DEVICE_CREATED=%d\n", created ? 1 : 0);
        return created ? 0 : 1;
    }

    if (!strcmp(argv[1], "plug") && argc >= 4) {
        UINT index = (UINT)atoi(argv[2]);
        UINT edid = (UINT)atoi(argv[3]);
        BOOL ok = MonitorPlugIn(index, edid, 10);
        if (!ok) {
            printf("PLUG FAILED: %s\n", GetLastMsg());
            return 1;
        }
        printf("PLUG OK index=%u edid=%u\n", index, edid);
        return 0;
    }

    if (!strcmp(argv[1], "modes") && argc >= 6) {
        UINT index = (UINT)atoi(argv[2]);
        int n = (argc - 3) / 3;
        if (n < 1 || n > 32) { usage(); return 2; }
        MonitorMode modes[32];
        for (int i = 0; i < n; i++) {
            modes[i].width = (DWORD)atoi(argv[3 + i * 3 + 0]);
            modes[i].height = (DWORD)atoi(argv[3 + i * 3 + 1]);
            modes[i].sync = (DWORD)atoi(argv[3 + i * 3 + 2]);
        }
        if (!MonitorModesUpdate(index, (UINT)n, modes)) {
            printf("MODES FAILED: %s\n", GetLastMsg());
            return 1;
        }
        printf("MODES OK index=%u count=%d\n", index, n);
        return 0;
    }

    if (!strcmp(argv[1], "out") && argc >= 3) {
        UINT index = (UINT)atoi(argv[2]);
        if (!MonitorPlugOut(index)) {
            printf("OUT FAILED: %s\n", GetLastMsg());
            return 1;
        }
        printf("OUT OK index=%u\n", index);
        return 0;
    }

    usage();
    return 2;
}
