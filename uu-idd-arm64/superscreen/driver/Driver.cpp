/*++

Copyright (c) Microsoft Corporation

Abstract:

    This module contains a sample implementation of an indirect display driver. See the included README.md file and the
    various TODO blocks throughout this file and all accompanying files for information on building a production driver.

    MSDN documentation on indirect displays can be found at https://msdn.microsoft.com/en-us/library/windows/hardware/mt761968(v=vs.85).aspx.

Environment:

    User Mode, UMDF

    For tracing log, use Inflight Trace Record (IFR) https://docs.microsoft.com/en-us/windows-hardware/drivers/wdf/using-wpp-software-tracing-in-kmdf-and-umdf-2-drivers
    // https://docs.microsoft.com/en-us/windows-hardware/drivers/devtest/adding-wpp-software-tracing-to-a-windows-driver#step-5-instrument-the-driver-code-to-generate-trace-messages-at-appropriate-points
--*/

#include <tchar.h>
#include <cstdarg>
#include <cstdio>
#include <cstring>

#include "Driver.h"
#include "Driver.tmh"
#include "Public.h"

//
// Define an Interface Guid for GameViewerIddDriver device class.
// This GUID is used to register (IoRegisterDeviceInterface)
// an instance of an interface so that user application
// can control the GameViewerIddDriver device.
// Matches the GUID exposed by UU Remote's GameViewerServer (and its x64 driver).
//
const GUID GUID_DEVINTERFACE_IDD_DRIVER_DEVICE = \
    { 0xC5710012, 0xF569, 0x4079, { 0x84, 0x14,  0x56,  0x4A,  0xB6,  0x32,  0x83,  0x47 } };
//{C5710012-F569-4079-8414-564AB6328347}


using namespace std;
using namespace Microsoft::IndirectDisp;
using namespace Microsoft::WRL;

// Global mode table used by EvtIddCxParseMonitorDescription. IddCx calls the
// parse callback before a monitor object exists, so it cannot read the
// per-monitor snapshot; UU's 0x30C010 pre-config arrives just before plug-in.
static SRWLOCK g_parseModeLock = SRWLOCK_INIT;
static flex::List g_parseModeList{};

static bool ListsEqual(const flex::List& a, const flex::List& b)
{
    if (a.count != b.count) return false;
    for (UINT i = 0; i < a.count; ++i) {
        if (a.entries[i].width != b.entries[i].width ||
            a.entries[i].height != b.entries[i].height ||
            a.entries[i].hz != b.entries[i].hz) return false;
    }
    return true;
}

static void SetParseModeList(const flex::List& list)
{
    AcquireSRWLockExclusive(&g_parseModeLock);
    g_parseModeList = list;
    ReleaseSRWLockExclusive(&g_parseModeLock);
}

static flex::List GetParseModeList()
{
    AcquireSRWLockShared(&g_parseModeLock);
    flex::List copy = g_parseModeList;
    ReleaseSRWLockShared(&g_parseModeLock);
    if (!copy.count) copy.defaults();
    return copy;
}

// Low-frequency lifecycle diagnostics only (IOCTL / swapchain assign / stop).
// Kept in a lock-free in-memory ring so display/DWM callback threads never
// touch the filesystem. Read it back with IOCTL_CHANGER_IDD_GET_LOG.
constexpr int kStabSlots = 128;
constexpr int kStabLine = 160;
static char g_stabRing[kStabSlots][kStabLine];
static volatile LONG g_stabNext = 0;

static void StabLog(const char* fmt, ...)
{
    char buf[kStabLine];
    SYSTEMTIME st;
    GetLocalTime(&st);
    int n = _snprintf_s(buf, sizeof(buf), _TRUNCATE, "%02u:%02u:%02u.%03u [%u] ",
        st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, GetCurrentThreadId());
    va_list ap;
    va_start(ap, fmt);
    if (n > 0) _vsnprintf_s(buf + n, sizeof(buf) - n, _TRUNCATE, fmt, ap);
    va_end(ap);
    size_t len = strnlen_s(buf, sizeof(buf));
    if (len < sizeof(buf) - 1) { buf[len++] = '\n'; buf[len] = 0; }
    LONG idx = InterlockedIncrement(&g_stabNext) - 1;
    strncpy_s(g_stabRing[idx % kStabSlots], kStabLine, buf, _TRUNCATE);
}

// Write-through file log for the control path only (never called from DWM /
// swap-chain callbacks). Survives a watchdog reset so a plug/unplug storm can
// be reconstructed after the fact. Rotated at 512 KB to avoid unbounded growth.
static SRWLOCK g_ioLogLock = SRWLOCK_INIT;
static constexpr ULONGLONG kMaxIoLogBytes = 512ULL * 1024ULL;

static void IoLog(const char* fmt, ...)
{
    static constexpr LPCWSTR kLogPath = L"C:\\ProgramData\\uu-vdd-io.log";
    static constexpr LPCWSTR kOldLogPath = L"C:\\ProgramData\\uu-vdd-io.log.old";
    char buf[256];
    SYSTEMTIME st;
    GetLocalTime(&st);
    int n = _snprintf_s(buf, sizeof(buf), _TRUNCATE, "%02u:%02u:%02u.%03u ",
        st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
    va_list ap;
    va_start(ap, fmt);
    if (n > 0) _vsnprintf_s(buf + n, sizeof(buf) - n, _TRUNCATE, fmt, ap);
    va_end(ap);
    size_t len = strnlen_s(buf, sizeof(buf));
    if (len < sizeof(buf) - 1) { buf[len++] = '\n'; buf[len] = 0; }

    AcquireSRWLockExclusive(&g_ioLogLock);
    WIN32_FILE_ATTRIBUTE_DATA info{};
    if (GetFileAttributesExW(kLogPath, GetFileExInfoStandard, &info)) {
        ULARGE_INTEGER sz{};
        sz.LowPart = info.nFileSizeLow;
        sz.HighPart = info.nFileSizeHigh;
        if (sz.QuadPart >= kMaxIoLogBytes) {
            MoveFileExW(kLogPath, kOldLogPath, MOVEFILE_REPLACE_EXISTING);
        }
    }
    HANDLE h = CreateFileW(kLogPath, FILE_APPEND_DATA,
        FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_WRITE_THROUGH, nullptr);
    if (h != INVALID_HANDLE_VALUE) {
        DWORD written = 0;
        WriteFile(h, buf, (DWORD)len, &written, nullptr);
        CloseHandle(h);
    }
    ReleaseSRWLockExclusive(&g_ioLogLock);
}

#pragma region SampleMonitors

static constexpr DWORD IDD_SAMPLE_MONITOR_COUNT = 3; // If monitor count > ARRAYSIZE(s_SampleMonitors), we create edid-less monitors

// Default modes reported for edid-less monitors. The first mode is set as preferred
static const struct IndirectSampleMonitor::SampleMonitorMode s_SampleDefaultModes[] = 
{
    { 1920, 1080, 60 },
    { 1600,  900, 60 },
    { 1024,  768, 75 },
};

// FOR SAMPLE PURPOSES ONLY, Static info about monitors that will be reported to OS
static const struct IndirectSampleMonitor s_SampleMonitors[] =
{
    // Modified EDID from Dell S2719DGF
    {
        {
            0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0x00,0x10,0xAC,0xE6,0xD0,0x55,0x5A,0x4A,0x30,0x24,0x1D,0x01,
            0x04,0xA5,0x3C,0x22,0x78,0xFB,0x6C,0xE5,0xA5,0x55,0x50,0xA0,0x23,0x0B,0x50,0x54,0x00,0x02,0x00,
            0xD1,0xC0,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x58,0xE3,0x00,
            0xA0,0xA0,0xA0,0x29,0x50,0x30,0x20,0x35,0x00,0x55,0x50,0x21,0x00,0x00,0x1A,0x00,0x00,0x00,0xFF,
            0x00,0x37,0x4A,0x51,0x58,0x42,0x59,0x32,0x0A,0x20,0x20,0x20,0x20,0x20,0x00,0x00,0x00,0xFC,0x00,
            0x53,0x32,0x37,0x31,0x39,0x44,0x47,0x46,0x0A,0x20,0x20,0x20,0x20,0x00,0x00,0x00,0xFD,0x00,0x28,
            0x9B,0xFA,0xFA,0x40,0x01,0x0A,0x20,0x20,0x20,0x20,0x20,0x20,0x00,0x2C
        },
        {
            { 2560, 1440, 144 },
            { 1920, 1080,  60 },
            { 1024,  768,  60 },
        },
        0
    },
    // Modified EDID from Lenovo Y27fA
    {
        {
            0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0x00,0x30,0xAE,0xBF,0x65,0x01,0x01,0x01,0x01,0x20,0x1A,0x01,
            0x04,0xA5,0x3C,0x22,0x78,0x3B,0xEE,0xD1,0xA5,0x55,0x48,0x9B,0x26,0x12,0x50,0x54,0x00,0x08,0x00,
            0xA9,0xC0,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x01,0x68,0xD8,0x00,
            0x18,0xF1,0x70,0x2D,0x80,0x58,0x2C,0x45,0x00,0x53,0x50,0x21,0x00,0x00,0x1E,0x00,0x00,0x00,0x10,
            0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xFD,0x00,
            0x30,0x92,0xB4,0xB4,0x22,0x01,0x0A,0x20,0x20,0x20,0x20,0x20,0x20,0x00,0x00,0x00,0xFC,0x00,0x4C,
            0x45,0x4E,0x20,0x59,0x32,0x37,0x66,0x41,0x0A,0x20,0x20,0x20,0x00,0x11
        },
        {
            { 3840, 2160,  60 },
            { 1600,  900,  60 },
            { 1024,  768,  60 },
        },
        0
    }
    // Another EDID
    // https://github.com/roshkins/IddSampleDriver/blob/df7238c1f242e1093cdcab0ea749f34094570283/IddSampleDriver/Driver.cpp#L419
};

#pragma endregion

#pragma region helpers

static inline void FillSignalInfo(DISPLAYCONFIG_VIDEO_SIGNAL_INFO& Mode, DWORD Width, DWORD Height, DWORD VSync, bool bMonitorMode)
{
    Mode.totalSize.cx = Mode.activeSize.cx = Width;
    Mode.totalSize.cy = Mode.activeSize.cy = Height;

    // See https://docs.microsoft.com/en-us/windows/win32/api/wingdi/ns-wingdi-displayconfig_video_signal_info
    Mode.AdditionalSignalInfo.vSyncFreqDivider = bMonitorMode ? 0 : 1;
    Mode.AdditionalSignalInfo.videoStandard = 255;

    Mode.vSyncFreq.Numerator = VSync;
    Mode.vSyncFreq.Denominator = 1;
    Mode.hSyncFreq.Numerator = VSync * Height;
    Mode.hSyncFreq.Denominator = 1;

    Mode.scanLineOrdering = DISPLAYCONFIG_SCANLINE_ORDERING_PROGRESSIVE;

    Mode.pixelRate = ((UINT64) VSync) * ((UINT64) Width) * ((UINT64) Height);
}

static IDDCX_MONITOR_MODE CreateIddCxMonitorMode(DWORD Width, DWORD Height, DWORD VSync, IDDCX_MONITOR_MODE_ORIGIN Origin = IDDCX_MONITOR_MODE_ORIGIN_DRIVER)
{
    IDDCX_MONITOR_MODE Mode = {};

    Mode.Size = sizeof(Mode);
    Mode.Origin = Origin;
    FillSignalInfo(Mode.MonitorVideoSignalInfo, Width, Height, VSync, true);

    return Mode;
}

static IDDCX_TARGET_MODE CreateIddCxTargetMode(DWORD Width, DWORD Height, DWORD VSync)
{
    IDDCX_TARGET_MODE Mode = {};

    Mode.Size = sizeof(Mode);
    FillSignalInfo(Mode.TargetVideoSignalInfo.targetVideoSignalInfo, Width, Height, VSync, false);

    return Mode;
}

#pragma endregion

extern "C" DRIVER_INITIALIZE DriverEntry;

EVT_WDF_DRIVER_UNLOAD RustDeskIddDriverUnload;
EVT_WDF_DRIVER_DEVICE_ADD IddRustDeskDeviceAdd;
EVT_WDF_DEVICE_D0_ENTRY IddRustDeskDeviceD0Entry;

// https://docs.microsoft.com/en-us/windows-hardware/drivers/kernel/defining-i-o-control-codes
EVT_IDD_CX_DEVICE_IO_CONTROL IddRustDeskIoDeviceControl;

EVT_IDD_CX_ADAPTER_INIT_FINISHED IddRustDeskAdapterInitFinished;
EVT_IDD_CX_ADAPTER_COMMIT_MODES IddRustDeskAdapterCommitModes;

EVT_IDD_CX_PARSE_MONITOR_DESCRIPTION IddRustDeskParseMonitorDescription;
EVT_IDD_CX_MONITOR_GET_DEFAULT_DESCRIPTION_MODES IddRustDeskMonitorGetDefaultModes;
EVT_IDD_CX_MONITOR_QUERY_TARGET_MODES IddRustDeskMonitorQueryModes;

EVT_IDD_CX_MONITOR_ASSIGN_SWAPCHAIN IddRustDeskMonitorAssignSwapChain;
EVT_IDD_CX_MONITOR_UNASSIGN_SWAPCHAIN IddRustDeskMonitorUnassignSwapChain;

struct IndirectDeviceContextWrapper
{
    IndirectDeviceContext* pContext;

    void Cleanup()
    {
        delete pContext;
        pContext = nullptr;
    }
};

struct IndirectMonitorContextWrapper
{
    IndirectMonitorContext* pContext;
    // WDF zeroes context memory. Do not place nontrivial C++ objects here.
    SRWLOCK modesLock;
    flex::List published;
    flex::List snapshot() {
        AcquireSRWLockShared(&modesLock);
        auto copy = published;
        ReleaseSRWLockShared(&modesLock);
        if (!copy.count) copy.defaults();
        return copy;
    }
    void publish(const flex::List& incoming) {
        AcquireSRWLockExclusive(&modesLock);
        published = incoming;
        ReleaseSRWLockExclusive(&modesLock);
    }

    void Cleanup()
    {
        delete pContext;
        pContext = nullptr;
    }
};

// This macro creates the methods for accessing an IndirectDeviceContextWrapper as a context for a WDF object
WDF_DECLARE_CONTEXT_TYPE(IndirectDeviceContextWrapper);

WDF_DECLARE_CONTEXT_TYPE(IndirectMonitorContextWrapper);

static WDF_OBJECT_ATTRIBUTES CreateMonitorObjectAttributes()
{
    WDF_OBJECT_ATTRIBUTES attributes;
    WDF_OBJECT_ATTRIBUTES_INIT_CONTEXT_TYPE(&attributes, IndirectMonitorContextWrapper);
    attributes.EvtCleanupCallback = [](WDFOBJECT monitor)
    {
        WdfObjectGet_IndirectMonitorContextWrapper(monitor)->Cleanup();
    };
    return attributes;
}

extern "C" BOOL WINAPI DllMain(
    _In_ HINSTANCE hInstance,
    _In_ UINT dwReason,
    _In_opt_ LPVOID lpReserved)
{
    UNREFERENCED_PARAMETER(hInstance);
    UNREFERENCED_PARAMETER(lpReserved);
    UNREFERENCED_PARAMETER(dwReason);

    return TRUE;
}

_Use_decl_annotations_
extern "C" NTSTATUS DriverEntry(
    PDRIVER_OBJECT  pDriverObject,
    PUNICODE_STRING pRegistryPath
)
{
    WDF_DRIVER_CONFIG Config;
    NTSTATUS Status;

    WDF_OBJECT_ATTRIBUTES Attributes;
    WDF_OBJECT_ATTRIBUTES_INIT(&Attributes);

    WPP_INIT_TRACING(pDriverObject, pRegistryPath);

    WDF_DRIVER_CONFIG_INIT(&Config,
        IddRustDeskDeviceAdd
    );
    Config.EvtDriverUnload = RustDeskIddDriverUnload;

    // The WdfDriverCreate method creates a framework driver object for the calling driver.
    Status = WdfDriverCreate(pDriverObject, pRegistryPath, &Attributes, &Config, WDF_NO_HANDLE);
    if (!NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! cannot create device %!STATUS!",
            Status);
        WPP_CLEANUP(WdfDriverWdmGetDriverObject(Driver));
    }
    else
    {
        TraceEvents(TRACE_LEVEL_INFORMATION,
            TRACE_DRIVER,
            "%!FUNC! driver created with path %wZ",
            pRegistryPath);
    }

    return Status;
}

_Use_decl_annotations_
void RustDeskIddDriverUnload(_In_ WDFDRIVER /*Driver*/)
{
    WPP_CLEANUP(WdfDriverWdmGetDriverObject(Driver));
}

// https://community.osr.com/discussion/290895/how-to-realize-hot-plug-function-of-virtual-display-with-indirect-display
// Hi,
// in Indirect display driver, after use WdfDeviceCreateDeviceInterface to create guid, 
// you should use IddCxDeviceInitialize, IddDeviceIoControl is not the same as other wdf's DeviceIoControl function,
// his first argument is WDFDEVICE Device,not WDFQUEUE,
// so you don't need to use WdfIoQueueCreate to create a queue to receive I / O queue message.
// After all of the above, you should create IOCTL code, this can establish communication between applicationand idd device.
_Use_decl_annotations_
NTSTATUS IddRustDeskDeviceAdd(WDFDRIVER Driver, PWDFDEVICE_INIT pDeviceInit)
{
    NTSTATUS Status = STATUS_SUCCESS;
    WDF_PNPPOWER_EVENT_CALLBACKS PnpPowerCallbacks;

    UNREFERENCED_PARAMETER(Driver);

    // Register for power callbacks - in this sample only power-on is needed
    WDF_PNPPOWER_EVENT_CALLBACKS_INIT(&PnpPowerCallbacks);
    PnpPowerCallbacks.EvtDeviceD0Entry = IddRustDeskDeviceD0Entry;
    WdfDeviceInitSetPnpPowerEventCallbacks(pDeviceInit, &PnpPowerCallbacks);

    IDD_CX_CLIENT_CONFIG IddConfig;
    IDD_CX_CLIENT_CONFIG_INIT(&IddConfig);

    // If the driver wishes to handle custom IoDeviceControl requests, it's necessary to use this callback since IddCx
    // redirects IoDeviceControl requests to an internal queue. This sample does not need this.
    // https://docs.microsoft.com/en-us/windows-hardware/drivers/display/iddcx-objects
    IddConfig.EvtIddCxDeviceIoControl = IddRustDeskIoDeviceControl;

    IddConfig.EvtIddCxAdapterInitFinished = IddRustDeskAdapterInitFinished;

    IddConfig.EvtIddCxParseMonitorDescription = IddRustDeskParseMonitorDescription;
    IddConfig.EvtIddCxMonitorGetDefaultDescriptionModes = IddRustDeskMonitorGetDefaultModes;
    IddConfig.EvtIddCxMonitorQueryTargetModes = IddRustDeskMonitorQueryModes;
    IddConfig.EvtIddCxAdapterCommitModes = IddRustDeskAdapterCommitModes;
    IddConfig.EvtIddCxMonitorAssignSwapChain = IddRustDeskMonitorAssignSwapChain;
    IddConfig.EvtIddCxMonitorUnassignSwapChain = IddRustDeskMonitorUnassignSwapChain;

    Status = IddCxDeviceInitConfig(pDeviceInit, &IddConfig);
    if (!NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! cannot init device config %!STATUS!",
            Status);
        return Status;
    }

    WDF_OBJECT_ATTRIBUTES Attr;
    WDF_OBJECT_ATTRIBUTES_INIT_CONTEXT_TYPE(&Attr, IndirectDeviceContextWrapper);
    Attr.EvtCleanupCallback = [](WDFOBJECT Object)
    {
        // Automatically cleanup the context when the WDF object is about to be deleted
        auto* pContext = WdfObjectGet_IndirectDeviceContextWrapper(Object);
        if (pContext)
        {
            pContext->Cleanup();
        }
    };

    WDFDEVICE Device = nullptr;
    Status = WdfDeviceCreate(&pDeviceInit, &Attr, &Device);
    if (!NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! cannot create device %!STATUS!",
            Status);
        return Status;
    }

    //
    // Create device interface for this device. The interface will be
    // enabled by the framework when we return from StartDevice successfully.
    // Clients of this driver will open this interface and send ioctls.
    //
    Status = WdfDeviceCreateDeviceInterface(
        Device,
        &GUID_DEVINTERFACE_IDD_DRIVER_DEVICE,
        NULL // No Reference String. If you provide one it will appended to the
    );   // symbolic link. Some drivers register multiple interfaces for the same device
         // and use the reference string to distinguish between them
    if (!NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! WdfDeviceCreateDeviceInterface failed %!STATUS!",
            Status);
        return Status;
    }

    Status = IddCxDeviceInitialize(Device);
    if (!NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! cannot initialize device %!STATUS!",
            Status);
        return Status;
    }

    // Create a new device context object and attach it to the WDF device object
    auto* pContext = WdfObjectGet_IndirectDeviceContextWrapper(Device);
    pContext->pContext = new IndirectDeviceContext(Device);

    return Status;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskDeviceD0Entry(WDFDEVICE Device, WDF_POWER_DEVICE_STATE PreviousState)
{
    UNREFERENCED_PARAMETER(PreviousState);

    // This function is called by WDF to start the device in the fully-on power state.

    auto* pContext = WdfObjectGet_IndirectDeviceContextWrapper(Device);
    pContext->pContext->InitAdapter();

    return STATUS_SUCCESS;
}

#pragma region Direct3DDevice

Direct3DDevice::Direct3DDevice(LUID AdapterLuid) : AdapterLuid(AdapterLuid)
{

}

Direct3DDevice::Direct3DDevice()
{
    AdapterLuid = LUID{};
}

HRESULT Direct3DDevice::Init()
{
    // The DXGI factory could be cached, but if a new render adapter appears on the system, a new factory needs to be
    // created. If caching is desired, check DxgiFactory->IsCurrent() each time and recreate the factory if !IsCurrent.
    HRESULT hr = CreateDXGIFactory2(0, IID_PPV_ARGS(&DxgiFactory));
    if (FAILED(hr))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! cannot create dxgi factory2 %!HRESULT!",
            hr);
        return hr;
    }

    // Find the specified render adapter
    hr = DxgiFactory->EnumAdapterByLuid(AdapterLuid, IID_PPV_ARGS(&Adapter));
    if (FAILED(hr))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! cannot enum adapter by luid %!HRESULT!",
            hr);
        return hr;
    }

    // Create a D3D device using the render adapter. BGRA support is required by the WHQL test suite.
    hr = D3D11CreateDevice(
        Adapter.Get(),
        D3D_DRIVER_TYPE_UNKNOWN,
        nullptr,
        D3D11_CREATE_DEVICE_BGRA_SUPPORT,
        nullptr,
        0,
        D3D11_SDK_VERSION,
        &Device,
        nullptr,
        &DeviceContext);
    if (FAILED(hr))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! cannot create d3d11 device %!HRESULT!",
            hr);

        // If creating the D3D device failed, it's possible the render GPU was lost (e.g. detachable GPU) or else the
        // system is in a transient state.
        return hr;
    }

    return S_OK;
}

#pragma endregion

#pragma region SwapChainProcessor

shared_ptr<SwapChainProcessor> SwapChainProcessor::Start(IDDCX_SWAPCHAIN hSwapChain, shared_ptr<Direct3DDevice> Device, HANDLE NewFrameEvent)
{
    auto p = shared_ptr<SwapChainProcessor>(new SwapChainProcessor(hSwapChain, Device, NewFrameEvent));
    p->m_thread = std::thread([p]() { p->Run(); });
    return p;
}

SwapChainProcessor::SwapChainProcessor(IDDCX_SWAPCHAIN hSwapChain, shared_ptr<Direct3DDevice> Device, HANDLE NewFrameEvent)
    : m_hSwapChain(hSwapChain), m_Device(Device), m_hAvailableBufferEvent(NewFrameEvent)
{
    m_hTerminateEvent.Attach(CreateEvent(nullptr, FALSE, FALSE, nullptr));
}

SwapChainProcessor::~SwapChainProcessor()
{
    // Signal only. The worker holds its own shared_ptr; do not block the
    // display thread waiting for an in-flight IddCx call to return.
    SetEvent(m_hTerminateEvent.Get());
    if (m_thread.joinable())
    {
        m_thread.detach();
    }
}

void SwapChainProcessor::RequestStop()
{
    StabLog("proc stop requested");
    SetEvent(m_hTerminateEvent.Get());
}

void SwapChainProcessor::Run()
{
    StabLog("proc run start");
    // For improved performance, make use of the Multimedia Class Scheduler Service, which will intelligently
    // prioritize this thread for improved throughput in high CPU-load scenarios.
    DWORD AvTask = 0;
    HANDLE AvTaskHandle = AvSetMmThreadCharacteristics(_T("Distribution"), &AvTask);

    RunCore();

    StabLog("proc run exit");
    // Always delete the swap-chain object when swap-chain processing loop terminates in order to kick the system to
    // provide a new swap-chain if necessary.
    WdfObjectDelete((WDFOBJECT)m_hSwapChain);
    m_hSwapChain = nullptr;

    AvRevertMmThreadCharacteristics(AvTaskHandle);
    m_done.store(true);
}

static bool CompleteDiscardedFrame(IDDCX_SWAPCHAIN swapChain, const IDDCX_METADATA& metadata)
{
    LARGE_INTEGER acquireTime = {};
    QueryPerformanceCounter(&acquireTime);

    ComPtr<IDXGIResource> acquiredBuffer;
    acquiredBuffer.Attach(metadata.pSurface);
    acquiredBuffer.Reset();

    const HRESULT finishResult = IddCxSwapChainFinishedProcessingFrame(swapChain);
    if (FAILED(finishResult))
    {
        TraceEvents(TRACE_LEVEL_ERROR, TRACE_DRIVER,
            "%!FUNC! cannot finish processing frame %!HRESULT!", finishResult);
        return false;
    }

    // IddCx rejects a statistics report without a nonzero presentation frame number.
    if (metadata.PresentationFrameNumber == 0)
    {
        TraceEvents(TRACE_LEVEL_RESERVED7, TRACE_DRIVER,
            "%!FUNC! frame completed without a presentation number; no statistics reported");
        return true;
    }

    // This virtual display discards the acquired surface without encoding or transmitting it.
    constexpr UINT unslicedFrameCount = 1;
    IDARG_IN_REPORTFRAMESTATISTICS report = {};
    auto& statistics = report.FrameStatistics;
    statistics.Size = sizeof(statistics);
    statistics.PresentationFrameNumber = metadata.PresentationFrameNumber;
    statistics.FrameStatus = IDDCX_FRAME_STATUS_DROPPED;
    statistics.FrameSliceTotal = unslicedFrameCount;
    statistics.FrameAcquireQpcTime = static_cast<UINT64>(acquireTime.QuadPart);

    const NTSTATUS reportStatus = IddCxSwapChainReportFrameStatistics(swapChain, &report);
    if (!NT_SUCCESS(reportStatus))
    {
        TraceEvents(TRACE_LEVEL_ERROR, TRACE_DRIVER,
            "%!FUNC! cannot report frame statistics %!STATUS!", reportStatus);
        return false;
    }

    return true;
}

void SwapChainProcessor::RunCore()
{
    // Get the DXGI device interface
    ComPtr<IDXGIDevice> DxgiDevice;
    HRESULT hr = m_Device->Device.As(&DxgiDevice);
    if (FAILED(hr))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! cannot convert dxgi device %!HRESULT!",
            hr);
        return;
    }

    IDARG_IN_SWAPCHAINSETDEVICE SetDevice = {};
    SetDevice.pDevice = DxgiDevice.Get();

    hr = IddCxSwapChainSetDevice(m_hSwapChain, &SetDevice);
    if (FAILED(hr))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DRIVER,
            "%!FUNC! failed, swap chain set device %!HRESULT!",
            hr);
        return;
    }

    TraceEvents(TRACE_LEVEL_RESERVED7, TRACE_DRIVER, "%!FUNC! begin acquire and release buffers in a loop");

    // Acquire and release buffers in a loop
    for (;;)
    {
        // Ask for the next buffer from the producer
        IDARG_OUT_RELEASEANDACQUIREBUFFER Buffer = {};
        hr = IddCxSwapChainReleaseAndAcquireBuffer(m_hSwapChain, &Buffer);

        // AcquireBuffer immediately returns STATUS_PENDING if no buffer is yet available
        if (hr == E_PENDING)
        {
            // We must wait for a new buffer
            HANDLE WaitHandles [] =
            {
                m_hAvailableBufferEvent,
                m_hTerminateEvent.Get()
            };
            DWORD WaitResult = WaitForMultipleObjects(ARRAYSIZE(WaitHandles), WaitHandles, FALSE, 16);
            if (WaitResult == WAIT_OBJECT_0 || WaitResult == WAIT_TIMEOUT)
            {
                // We have a new buffer, so try the AcquireBuffer again
                continue;
            }
            else if (WaitResult == WAIT_OBJECT_0 + 1)
            {
                // We need to terminate
                TraceEvents(TRACE_LEVEL_RESERVED7,
                    TRACE_DRIVER,
                    "%!FUNC! Terminate");
                break;
            }
            else
            {
                // The wait was cancelled or something unexpected happened
                hr = HRESULT_FROM_WIN32(WaitResult);

                TraceEvents(TRACE_LEVEL_RESERVED6,
                    TRACE_DRIVER,
                    "%!FUNC! The wait was cancelled or something unexpected happened %!HRESULT!",
                    hr);
                break;
            }
        }
        else if (SUCCEEDED(hr))
        {
            if (!CompleteDiscardedFrame(m_hSwapChain, Buffer.MetaData))
            {
                break;
            }
        }
        else
        {
            // The swap-chain was likely abandoned (e.g. DXGI_ERROR_ACCESS_LOST), so exit the processing loop
            TraceEvents(TRACE_LEVEL_ERROR,
                TRACE_DRIVER,
                "%!FUNC! The swap-chain was likely abandoned %!HRESULT!",
                hr);
            break;
        }
    }
}

#pragma endregion

#pragma region IndirectDeviceContext

IndirectDeviceContext::IndirectDeviceContext(_In_ WDFDEVICE WdfDevice)
    : m_AdapterInitStatus(STATUS_ERROR_ADAPTER_NOT_INIT)
    , m_WdfDevice(WdfDevice)
{
    m_Adapter = {};

    for (UINT i = 0; i < m_sMaxMonitorCount; i++)
    {
        m_Monitors[i] = NULL;
    }
    m_ModeTimer = CreateThreadpoolTimer(ModeTimerCallback, this, nullptr);
}

IndirectDeviceContext::~IndirectDeviceContext()
{
    if (m_ModeTimer)
    {
        SetThreadpoolTimer(m_ModeTimer, nullptr, 0, 0);
        WaitForThreadpoolTimerCallbacks(m_ModeTimer, TRUE);
        CloseThreadpoolTimer(m_ModeTimer);
        m_ModeTimer = nullptr;
    }
    for (UINT i = 0; i < m_sMaxMonitorCount; i++)
    {
        if (m_Monitors[i] != NULL)
        {
            // TODO: Plug out monitor
            m_Monitors[i] = NULL;
        }
    }
}

VOID CALLBACK IndirectDeviceContext::ModeTimerCallback(PTP_CALLBACK_INSTANCE /*Instance*/, PVOID Context, PTP_TIMER /*Timer*/)
{
    auto* self = static_cast<IndirectDeviceContext*>(Context);
    if (self)
    {
        self->FlushDeferredModes();
    }
}

void IndirectDeviceContext::ArmModeTimerLocked(ULONGLONG now)
{
    if (!m_ModeTimer) return;
    bool hasPending = false;
    ULONGLONG earliest = 0;
    for (UINT i = 0; i < m_sMaxMonitorCount; ++i)
    {
        if (m_DeferredModes[i].active && m_Monitors[i] != NULL)
        {
            if (!hasPending || m_DeferredModes[i].dueTick < earliest)
            {
                earliest = m_DeferredModes[i].dueTick;
                hasPending = true;
            }
        }
    }
    if (!hasPending)
    {
        SetThreadpoolTimer(m_ModeTimer, nullptr, 0, 0);
        return;
    }
    const ULONGLONG delayMs = (earliest > now) ? (earliest - now) : 1;
    const LONGLONG rel100ns = -static_cast<LONGLONG>(delayMs) * 10000LL;
    FILETIME ft{};
    ft.dwLowDateTime = static_cast<DWORD>(rel100ns & 0xFFFFFFFFULL);
    ft.dwHighDateTime = static_cast<DWORD>((static_cast<ULONGLONG>(rel100ns) >> 32) & 0xFFFFFFFFULL);
    SetThreadpoolTimer(m_ModeTimer, &ft, 0, 50);
}

NTSTATUS IndirectDeviceContext::ApplyOrDebounceModesLocked(UINT idx, const flex::List& list, const char* sourceTag)
{
    auto monitor = m_Monitors[idx];
    auto* state = WdfObjectGet_IndirectMonitorContextWrapper(monitor);
    const auto old = state->snapshot();
    auto& slot = m_DeferredModes[idx];
    const ULONGLONG now = GetTickCount64();

    if (ListsEqual(old, list))
    {
        slot.active = false;
        ArmModeTimerLocked(now);
        StabLog("%s nochange idx=%u count=%u", sourceTag, idx, list.count);
        return STATUS_SUCCESS;
    }

    // Windows Snap makes UU alternate mode lists several times a second.
    // Debounce with an 800 ms settle window and 2 s minimum apply interval,
    // backed by a trailing-edge threadpool timer so a single mode update is
    // still committed even if the caller never resends it.
    const bool readyNow = slot.active && ListsEqual(slot.list, list) && now >= slot.dueTick;
    if (!readyNow)
    {
        const bool sameAsPending = slot.active && ListsEqual(slot.list, list);
        if (!sameAsPending)
        {
            const ULONGLONG settleDue = now + 800;
            const ULONGLONG coolDue = slot.lastApplyTick ? (slot.lastApplyTick + 2000) : 0;
            slot.list = list;
            slot.dueTick = (settleDue > coolDue) ? settleDue : coolDue;
            slot.active = true;
        }
        ArmModeTimerLocked(now);
        StabLog("%s debounced idx=%u count=%u", sourceTag, idx, list.count);
        return STATUS_SUCCESS;
    }

    slot.active = false;
    ArmModeTimerLocked(now);
    auto modes = std::unique_ptr<IDDCX_TARGET_MODE[]>(new (std::nothrow) IDDCX_TARGET_MODE[list.count]);
    if (!modes) return STATUS_INSUFFICIENT_RESOURCES;
    for (UINT i = 0; i < list.count; ++i)
    {
        const auto& m = list.entries[i];
        modes[i] = CreateIddCxTargetMode(m.width, m.height, m.hz);
    }
    IDARG_IN_UPDATEMODES update{ IDDCX_UPDATE_REASON_OTHER, list.count, modes.get() };
    state->publish(list);
    const NTSTATUS status = IddCxMonitorUpdateModes(monitor, &update);
    if (!NT_SUCCESS(status)) state->publish(old);
    else slot.lastApplyTick = GetTickCount64();
    StabLog("%s applied idx=%u count=%u status=%08x", sourceTag, idx, list.count, (unsigned)status);
    return status;
}

void IndirectDeviceContext::FlushDeferredModes()
{
    std::lock_guard<std::mutex> lock(ioLock);
    const ULONGLONG now = GetTickCount64();
    for (UINT idx = 0; idx < m_sMaxMonitorCount; ++idx)
    {
        auto& slot = m_DeferredModes[idx];
        if (!slot.active) continue;
        if (m_Monitors[idx] == NULL)
        {
            slot.active = false;
            continue;
        }
        if (now < slot.dueTick) continue;

        const flex::List list = slot.list;
        slot.active = false;
        auto monitor = m_Monitors[idx];
        auto* state = WdfObjectGet_IndirectMonitorContextWrapper(monitor);
        const auto old = state->snapshot();
        if (ListsEqual(old, list))
        {
            StabLog("timer dedup idx=%u", idx);
            continue;
        }
        auto modes = std::unique_ptr<IDDCX_TARGET_MODE[]>(new (std::nothrow) IDDCX_TARGET_MODE[list.count]);
        if (!modes) continue;
        for (UINT i = 0; i < list.count; ++i)
        {
            const auto& m = list.entries[i];
            modes[i] = CreateIddCxTargetMode(m.width, m.height, m.hz);
        }
        IDARG_IN_UPDATEMODES update{ IDDCX_UPDATE_REASON_OTHER, list.count, modes.get() };
        state->publish(list);
        const NTSTATUS status = IddCxMonitorUpdateModes(monitor, &update);
        if (!NT_SUCCESS(status)) state->publish(old);
        else slot.lastApplyTick = GetTickCount64();
        StabLog("timer applied idx=%u count=%u status=%08x", idx, list.count, (unsigned)status);
        IoLog("timer applied idx=%u count=%u status=%08x", idx, list.count, (unsigned)status);
    }
    ArmModeTimerLocked(GetTickCount64());
}

void IndirectDeviceContext::InitAdapter()
{
    // ==============================
    // TODO: Update the below diagnostic information in accordance with the target hardware. The strings and version
    // numbers are used for telemetry and may be displayed to the user in some situations.
    //
    // This is also where static per-adapter capabilities are determined.
    // ==============================

    IDDCX_ADAPTER_CAPS AdapterCaps = {};
    AdapterCaps.Size = sizeof(AdapterCaps);

    // Declare basic feature support for the adapter (required)
    AdapterCaps.MaxMonitorsSupported = Microsoft::IndirectDisp::IndirectDeviceContext::GetMaxMonitorCount();
    AdapterCaps.EndPointDiagnostics.Size = sizeof(AdapterCaps.EndPointDiagnostics);
    AdapterCaps.EndPointDiagnostics.GammaSupport = IDDCX_FEATURE_IMPLEMENTATION_NONE;
    AdapterCaps.EndPointDiagnostics.TransmissionType = IDDCX_TRANSMISSION_TYPE_WIRED_OTHER;

    // Declare your device strings for telemetry (required)
    AdapterCaps.EndPointDiagnostics.pEndPointFriendlyName = L"DeskGuard Dynamic Display";
    AdapterCaps.EndPointDiagnostics.pEndPointManufacturerName = L"DeskGuard";
    AdapterCaps.EndPointDiagnostics.pEndPointModelName = L"Flex IDD";

    // Declare your hardware and firmware versions (required)
    IDDCX_ENDPOINT_VERSION Version = {};
    Version.Size = sizeof(Version);
    Version.MajorVer = 1;
    AdapterCaps.EndPointDiagnostics.pFirmwareVersion = &Version;
    AdapterCaps.EndPointDiagnostics.pHardwareVersion = &Version;

    // Initialize a WDF context that can store a pointer to the device context object
    WDF_OBJECT_ATTRIBUTES Attr;
    WDF_OBJECT_ATTRIBUTES_INIT_CONTEXT_TYPE(&Attr, IndirectDeviceContextWrapper);

    IDARG_IN_ADAPTER_INIT AdapterInit = {};
    AdapterInit.WdfDevice = m_WdfDevice;
    AdapterInit.pCaps = &AdapterCaps;
    AdapterInit.ObjectAttributes = &Attr;

    // Start the initialization of the adapter, which will trigger the AdapterFinishInit callback later
    IDARG_OUT_ADAPTER_INIT AdapterInitOut;
    NTSTATUS Status = IddCxAdapterInitAsync(&AdapterInit, &AdapterInitOut);

    if (NT_SUCCESS(Status))
    {
        // Store a reference to the WDF adapter handle
        m_Adapter = AdapterInitOut.AdapterObject;

        // Store the device context object into the WDF object context
        auto* pContext = WdfObjectGet_IndirectDeviceContextWrapper(AdapterInitOut.AdapterObject);
        pContext->pContext = this;

        TraceEvents(TRACE_LEVEL_INFORMATION,
            TRACE_DEVICE,
            "%!FUNC! init adapter done");
    }
    else
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! cannot init adapter %!STATUS!",
            Status);
    }
}

void IndirectDeviceContext::FinishInit(UINT ConnectorIndex)
{
    WDF_OBJECT_ATTRIBUTES Attr = CreateMonitorObjectAttributes();

    // In the sample driver, we report a monitor right away but a real driver would do this when a monitor connection event occurs
    IDDCX_MONITOR_INFO MonitorInfo = {};
    MonitorInfo.Size = sizeof(MonitorInfo);
    MonitorInfo.MonitorType = DISPLAYCONFIG_OUTPUT_TECHNOLOGY_HDMI;
    MonitorInfo.ConnectorIndex = ConnectorIndex;

    MonitorInfo.MonitorDescription.Size = sizeof(MonitorInfo.MonitorDescription);
    MonitorInfo.MonitorDescription.Type = IDDCX_MONITOR_DESCRIPTION_TYPE_EDID;
    if (ConnectorIndex >= m_sMaxMonitorCount)
    {
        MonitorInfo.MonitorDescription.DataSize = 0;
        MonitorInfo.MonitorDescription.pData = nullptr;
    }
    else
    {
        MonitorInfo.MonitorDescription.DataSize = IndirectSampleMonitor::szEdidBlock;
        MonitorInfo.MonitorDescription.pData = const_cast<BYTE*>(s_SampleMonitors[0].pEdidBlock);
    }

    // ==============================
    // TODO: The monitor's container ID should be distinct from "this" device's container ID if the monitor is not
    // permanently attached to the display adapter device object. The container ID is typically made unique for each
    // monitor and can be used to associate the monitor with other devices, like audio or input devices. In this
    // sample we generate a random container ID GUID, but it's best practice to choose a stable container ID for a
    // unique monitor or to use "this" device's container ID for a permanent/integrated monitor.
    // ==============================

    // Create a container ID
    CoCreateGuid(&MonitorInfo.MonitorContainerId);

    IDARG_IN_MONITORCREATE MonitorCreate = {};
    MonitorCreate.ObjectAttributes = &Attr;
    MonitorCreate.pMonitorInfo = &MonitorInfo;

    // Create a monitor object with the specified monitor descriptor
    IDARG_OUT_MONITORCREATE MonitorCreateOut;
    NTSTATUS Status = IddCxMonitorCreate(m_Adapter, &MonitorCreate, &MonitorCreateOut);
    if (NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_INFORMATION,
            TRACE_DEVICE,
            "%!FUNC! create monitor done");

        // Create a new monitor context object and attach it to the Idd monitor object
        auto* pMonitorContextWrapper = WdfObjectGet_IndirectMonitorContextWrapper(MonitorCreateOut.MonitorObject);
        pMonitorContextWrapper->pContext = new IndirectMonitorContext(MonitorCreateOut.MonitorObject);

        // Tell the OS that the monitor has been plugged in
        IDARG_OUT_MONITORARRIVAL ArrivalOut;
        Status = IddCxMonitorArrival(MonitorCreateOut.MonitorObject, &ArrivalOut);
        if (NT_SUCCESS(Status))
        {
            TraceEvents(TRACE_LEVEL_INFORMATION,
                TRACE_DEVICE,
                "%!FUNC! tell the OS that the monitor has been plugged in done");
        }
        else
        {
            TraceEvents(TRACE_LEVEL_ERROR,
                TRACE_DEVICE,
                "%!FUNC! cannot tell the OS that the monitor has been plugged in %!STATUS!",
                Status);
        }
    }
    else
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! cannot create monitor %!STATUS!",
            Status);
    }
}

NTSTATUS IndirectDeviceContext::CheckIndex(UINT index)
{
    if (index >= m_sMaxMonitorCount)
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! monitor index %u out of range %u", index, m_sMaxMonitorCount);
        return STATUS_ERROR_INDEX_OOR;
    }
    return STATUS_SUCCESS;
}

#define EARLY_RETURN_NTSTATUS(c) { NTSTATUS ret = (c); if (!NT_SUCCESS(ret)) { return ret; } }

NTSTATUS IndirectDeviceContext::PlugInMonitor(PCtlPlugIn Param)
{
    UINT ConnectorIndex = Param->ConnectorIndex;
    UINT MonitorEDID = Param->MonitorEDID;
    GUID ContainerID = Param->ContainerId;

    EARLY_RETURN_NTSTATUS(CheckIndex(ConnectorIndex));
    StabLog("plug begin idx=%u", ConnectorIndex);

    TraceEvents(TRACE_LEVEL_INFORMATION,
        TRACE_DEVICE,
        "%!FUNC! begin monitor %u",
        ConnectorIndex);

    if (!NT_SUCCESS(m_AdapterInitStatus))
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! adapter init failed %!STATUS!", m_AdapterInitStatus);
        return m_AdapterInitStatus;
    }

    if (m_Monitors[ConnectorIndex] != NULL)
    {
        // UU calls plug unconditionally after 0x30C010, including after a
        // lock-screen display change while the monitor is already present.
        // Returning MONITOR_EXISTS makes UU retry 25 times and then force an
        // out/in cycle, which is the hotplug storm. Apply the staged mode list
        // to the live monitor instead and report success (idempotent plug).
        const auto list = nextModes[ConnectorIndex].get(GetTickCount64());
        return ApplyOrDebounceModesLocked(ConnectorIndex, list, "plug idempotent");
    }

    WDF_OBJECT_ATTRIBUTES Attr = CreateMonitorObjectAttributes();

    // In the sample driver, we report a monitor right away but a real driver would do this when a monitor connection event occurs
    IDDCX_MONITOR_INFO MonitorInfo = {};
    MonitorInfo.Size = sizeof(MonitorInfo);
    MonitorInfo.MonitorType = DISPLAYCONFIG_OUTPUT_TECHNOLOGY_HDMI;
    MonitorInfo.ConnectorIndex = ConnectorIndex;

    MonitorInfo.MonitorDescription.Size = sizeof(MonitorInfo.MonitorDescription);
    MonitorInfo.MonitorDescription.Type = IDDCX_MONITOR_DESCRIPTION_TYPE_EDID;
    // UU expects the monitor to carry the Dell/Lenovo EDID it requested
    // (MonitorEDID 0/1). Keep that identity so UU recognises the virtual
    // display; ParseMonitorDescription still returns the staged flex modes.
    if (MonitorEDID >= ARRAYSIZE(s_SampleMonitors)) {
        MonitorInfo.MonitorDescription.DataSize = 0;
        MonitorInfo.MonitorDescription.pData = nullptr;
    } else {
        MonitorInfo.MonitorDescription.DataSize = IndirectSampleMonitor::szEdidBlock;
        MonitorInfo.MonitorDescription.pData = const_cast<BYTE*>(s_SampleMonitors[MonitorEDID].pEdidBlock);
    }

    MonitorInfo.MonitorContainerId = ContainerID;

    IDARG_IN_MONITORCREATE MonitorCreate = {};
    MonitorCreate.ObjectAttributes = &Attr;
    MonitorCreate.pMonitorInfo = &MonitorInfo;

    // Create a monitor object with the specified monitor descriptor
    IDARG_OUT_MONITORCREATE MonitorCreateOut;
    NTSTATUS Status = IddCxMonitorCreate(m_Adapter, &MonitorCreate, &MonitorCreateOut);
    if (NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_INFORMATION,
            TRACE_DEVICE,
            "%!FUNC! create monitor done");

        auto* state = WdfObjectGet_IndirectMonitorContextWrapper(MonitorCreateOut.MonitorObject);
        state->publish(nextModes[ConnectorIndex].get(GetTickCount64()));
        state->pContext = new (std::nothrow) IndirectMonitorContext(MonitorCreateOut.MonitorObject);
        if (!state->pContext) {
            WdfObjectDelete(MonitorCreateOut.MonitorObject);
            return STATUS_INSUFFICIENT_RESOURCES;
        }
        IDARG_OUT_MONITORARRIVAL ArrivalOut{};
        Status = IddCxMonitorArrival(MonitorCreateOut.MonitorObject, &ArrivalOut);
        if (NT_SUCCESS(Status))
        {
            TraceEvents(TRACE_LEVEL_INFORMATION,
                TRACE_DEVICE,
                "%!FUNC! monitor %u done",
                ConnectorIndex);

            nextModes[ConnectorIndex].clear();
            m_Monitors[ConnectorIndex] = MonitorCreateOut.MonitorObject;
            m_DeferredModes[ConnectorIndex].active = false;
            m_DeferredModes[ConnectorIndex].lastApplyTick = GetTickCount64();
        }
        else
        {
            TraceEvents(TRACE_LEVEL_ERROR,
                TRACE_DEVICE,
                "%!FUNC! cannot tell the OS that the monitor has been plugged in %!STATUS!",
                Status);
            (VOID)IddCxMonitorDeparture(MonitorCreateOut.MonitorObject);
        }
    }
    else
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! cannot create monitor %!STATUS!",
            Status);
    }
    return Status;
}

NTSTATUS IndirectDeviceContext::PlugOutMonitor(PCtlPlugOut Param)
{
    UINT ConnectorIndex = Param->ConnectorIndex;

    EARLY_RETURN_NTSTATUS(CheckIndex(ConnectorIndex));
    StabLog("out begin idx=%u", ConnectorIndex);

    TraceEvents(TRACE_LEVEL_INFORMATION,
        TRACE_DEVICE,
        "%!FUNC! begin monitor %u",
        ConnectorIndex);

    if (ConnectorIndex >= m_sMaxMonitorCount)
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! monitor index %u out of range %u", ConnectorIndex, m_sMaxMonitorCount);
        return STATUS_ERROR_INDEX_OOR;
    }

    if (m_Monitors[ConnectorIndex] == NULL)
    {
        // UU's disconnect cleanup calls plug-out for several connectors; a
        // "not exists" error makes it think cleanup failed and it never
        // restores the display. Plug-out must be idempotent too.
        m_DeferredModes[ConnectorIndex].active = false;
        ArmModeTimerLocked(GetTickCount64());
        StabLog("out idempotent none idx=%u", ConnectorIndex);
        return STATUS_SUCCESS;
    }
    m_DeferredModes[ConnectorIndex].active = false;
    ArmModeTimerLocked(GetTickCount64());
    IDDCX_MONITOR oldMonitor = m_Monitors[ConnectorIndex];
    NTSTATUS Status = IddCxMonitorDeparture(oldMonitor);
    if (NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_INFORMATION,
            TRACE_DEVICE,
            "%!FUNC! monitor %u done",
            ConnectorIndex);
        m_Monitors[ConnectorIndex] = NULL;
    }
    else
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! failed monitor %u %!STATUS!",
            ConnectorIndex,
            Status);
    }
    return Status;
}

NTSTATUS IndirectDeviceContext::UpdateMonitorModes(const flex::Request& req, bool prepare)
{
    const UINT idx = req.connector;
    EARLY_RETURN_NTSTATUS(CheckIndex(idx));
    StabLog("update idx=%u prepare=%d hasMonitor=%d count=%u", idx, prepare ? 1 : 0,
        m_Monitors[idx] ? 1 : 0, req.list.count);
    IoLog("update idx=%u prepare=%d hasMonitor=%d count=%u", idx, prepare ? 1 : 0,
        m_Monitors[idx] ? 1 : 0, req.list.count);
    SetParseModeList(req.list);

    // UU's original flow sends 0x30C010 before 0x30C004. Stage those modes so
    // arrival exposes the Android mode list before Windows creates a swap chain.
    if (prepare || !m_Monitors[idx]) {
        nextModes[idx].stage(req.list, GetTickCount64());
        return STATUS_SUCCESS;
    }

    // A live mode update goes through dedup + trailing-edge debounce so Snap
    // mode storms don't flash DWM while single updates still commit on time.
    return ApplyOrDebounceModesLocked(idx, req.list, "update");
}

IndirectMonitorContext::IndirectMonitorContext(_In_ IDDCX_MONITOR Monitor) :
    m_Monitor(Monitor)
{
}

IndirectMonitorContext::~IndirectMonitorContext()
{
    StopProcessor();
}

void IndirectMonitorContext::StopProcessor()
{
    if (m_ProcessingThread)
    {
        m_ProcessingThread->RequestStop();
        // Wait for the worker so the old swap-chain is deleted before the
        // unassign callback returns (normal case: 1-10 ms). Cap the wait so a
        // stuck in-flight IddCx call cannot freeze DWM forever; in that case
        // the shared_ptr keeps the processor alive until it exits.
        for (int i = 0; i < 50 && !m_ProcessingThread->IsDone(); ++i)
        {
            Sleep(10);
        }
        m_ProcessingThread.reset();
    }
    m_SwapChainActive.store(false);
}

void IndirectMonitorContext::AssignSwapChain(IDDCX_SWAPCHAIN SwapChain, LUID RenderAdapter, HANDLE NewFrameEvent)
{
    StabLog("assign begin");
    StopProcessor();

    auto Device = make_shared<Direct3DDevice>(RenderAdapter);
    if (FAILED(Device->Init()))
    {
        StabLog("assign d3d init failed");
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! cannot init Direct3DDevice");

        // It's important to delete the swap-chain if D3D initialization fails, so that the OS knows to generate a new
        // swap-chain and try again.
        WdfObjectDelete(SwapChain);
    }
    else
    {
        TraceEvents(TRACE_LEVEL_RESERVED7,
            TRACE_DEVICE,
            "%!FUNC! Init Direct3DDevice done");

        // Create a new swap-chain processing thread. The processor keeps
        // itself alive while the worker is in flight, so stop never blocks.
        m_ProcessingThread = SwapChainProcessor::Start(SwapChain, Device, NewFrameEvent);
        m_SwapChainActive.store(true);
    }
    StabLog("assign end active=%d", m_SwapChainActive.load() ? 1 : 0);
}

void IndirectMonitorContext::UnassignSwapChain()
{
    StabLog("unassign begin");
    // Stop processing the last swap-chain without waiting on the worker.
    StopProcessor();
    StabLog("unassign end");
}

#pragma endregion

#pragma region DDI Callbacks

_Use_decl_annotations_
VOID
IddRustDeskIoDeviceControl(WDFDEVICE Device, WDFREQUEST Request, size_t OutputBufferLength, size_t InputBufferLength, ULONG IoControlCode)
{
    TraceEvents(TRACE_LEVEL_INFORMATION,
        TRACE_DEVICE,
        "%!FUNC! receive io control code %ul, in buf len %u\n",
        IoControlCode,
        (unsigned)InputBufferLength);

    UNREFERENCED_PARAMETER(Request);
    UNREFERENCED_PARAMETER(OutputBufferLength);
    // UNREFERENCED_PARAMETER(InputBufferLength);
    // https://docs.microsoft.com/en-us/windows-hardware/drivers/display/iddcx-objects

    NTSTATUS Status = STATUS_SUCCESS;
    PVOID  Buffer;
    size_t BufSize;
    auto* pContext = WdfObjectGet_IndirectDeviceContextWrapper(Device);

    if(!pContext || !pContext->pContext) {
        WdfRequestComplete(Request,STATUS_DEVICE_NOT_READY);
        return;
    }
    {
    std::lock_guard<std::mutex> lock(pContext->pContext->ioLock);
    switch (IoControlCode)
    {
    case IOCTL_CHANGER_IDD_PLUG_IN:
        PCtlPlugIn pCtlPlugIn;
        Status = WdfRequestRetrieveInputBuffer(Request, sizeof(CtlPlugIn), &Buffer, &BufSize);
        if (!NT_SUCCESS(Status)) {
            TraceEvents(TRACE_LEVEL_ERROR,
                TRACE_DEVICE,
                "%!FUNC! cannot retrieve input buffer %!STATUS!",
                Status);
            break;
        }
        pCtlPlugIn = (PCtlPlugIn)Buffer;
        Status = pContext->pContext->PlugInMonitor(pCtlPlugIn);
        break;
    case IOCTL_CHANGER_IDD_PLUG_OUT:
        PCtlPlugOut pCtlPlugOut;
        Status = WdfRequestRetrieveInputBuffer(Request, sizeof(CtlPlugOut), &Buffer, &BufSize);
        if (!NT_SUCCESS(Status))
        {
            TraceEvents(TRACE_LEVEL_ERROR,
                TRACE_DEVICE,
                "%!FUNC! cannot retrieve input buffer %!STATUS!",
                Status);
            break;
        }
        pCtlPlugOut = (PCtlPlugOut)Buffer;
        Status = pContext->pContext->PlugOutMonitor(pCtlPlugOut);
        break;
    case IOCTL_PREPARE_MODES:
    case IOCTL_CHANGER_IDD_UPDATE_MONITOR_MODE:
    {
        flex::Request incoming{};
        Status = WdfRequestRetrieveInputBuffer(Request, sizeof(CtlMonitorModes), &Buffer, &BufSize);
        if(!NT_SUCCESS(Status)) break;
        if(BufSize < InputBufferLength || !flex::decode(Buffer,InputBufferLength,
             IndirectDeviceContext::GetMaxMonitorCount(),incoming)) {
            Status = STATUS_INVALID_PARAMETER;
            break;
        }
        Status=pContext->pContext->UpdateMonitorModes(incoming,IoControlCode==IOCTL_PREPARE_MODES);
        break;
    }
    case IOCTL_CHANGER_IDD_GET_LOG:
    {
        PVOID out = nullptr;
        size_t outSize = 0;
        Status = WdfRequestRetrieveOutputBuffer(Request, 1, &out, &outSize);
        if (!NT_SUCCESS(Status)) break;
        const size_t need = (size_t)kStabSlots * kStabLine;
        if (outSize < need) { Status = STATUS_BUFFER_TOO_SMALL; break; }
        LONG next = g_stabNext;
        size_t pos = 0;
        char* dst = static_cast<char*>(out);
        for (int i = 0; i < kStabSlots; ++i) {
            LONG idx = (next - kStabSlots + i) % kStabSlots;
            if (idx < 0) idx += kStabSlots;
            const char* line = g_stabRing[idx];
            size_t len = strnlen_s(line, kStabLine);
            if (!len) continue;
            if (pos + len >= need - 1) break;
            memcpy(dst + pos, line, len);
            pos += len;
        }
        dst[pos] = 0;
        WdfRequestCompleteWithInformation(Request, STATUS_SUCCESS, pos);
        return;
    }
    default:
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! unknown io ctrl code %ud",
            IoControlCode);
        Status = STATUS_NOT_IMPLEMENTED;
        break;
    }

    TraceEvents(TRACE_LEVEL_INFORMATION,
        TRACE_DEVICE,
        "%!FUNC! io control code %ul, %!STATUS!\n",
        IoControlCode, Status);
    StabLog("ioctl %x -> %08x", IoControlCode, (unsigned)Status);
    IoLog("ioctl %x -> %08x", IoControlCode, (unsigned)Status);

    }
    WdfRequestComplete(Request, Status);
}

// TODO: This function may not be called, why?
_Use_decl_annotations_
NTSTATUS IddRustDeskAdapterInitFinished(IDDCX_ADAPTER AdapterObject, const IDARG_IN_ADAPTER_INIT_FINISHED* pInArgs)
{
    TraceEvents(TRACE_LEVEL_VERBOSE, TRACE_DEVICE, "%!FUNC! called");

    // This is called when the OS has finished setting up the adapter for use by the IddCx driver. It's now possible
    // to report attached monitors.

    auto* pDeviceContextWrapper = WdfObjectGet_IndirectDeviceContextWrapper(AdapterObject);
    auto Status = pInArgs->AdapterInitStatus;
    if (NT_SUCCESS(Status))
    {
        TraceEvents(TRACE_LEVEL_INFORMATION,
            TRACE_DEVICE,
            "%!FUNC! adapter init finished success");

        //for (DWORD i = 0; i < IDD_SAMPLE_MONITOR_COUNT; i++)
        //{
        //    pDeviceContextWrapper->pContext->FinishInit(i);
        //}
    }
    else
    {
        TraceEvents(TRACE_LEVEL_ERROR,
            TRACE_DEVICE,
            "%!FUNC! adapter init finished failed %!STATUS!",
            Status);
    }

    pDeviceContextWrapper->pContext->SetAdapterInitStatus(Status);
    return STATUS_SUCCESS;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskAdapterCommitModes(IDDCX_ADAPTER AdapterObject, const IDARG_IN_COMMITMODES* pInArgs)
{
    TraceEvents(TRACE_LEVEL_VERBOSE, TRACE_DEVICE, "%!FUNC! called");

    UNREFERENCED_PARAMETER(AdapterObject);
    UNREFERENCED_PARAMETER(pInArgs);

    // For the sample, do nothing when modes are picked - the swap-chain is taken care of by IddCx

    // ==============================
    // TODO: In a real driver, this function would be used to reconfigure the device to commit the new modes. Loop
    // through pInArgs->pPaths and look for IDDCX_PATH_FLAGS_ACTIVE. Any path not active is inactive (e.g. the monitor
    // should be turned off).
    // ==============================

    return STATUS_SUCCESS;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskParseMonitorDescription(const IDARG_IN_PARSEMONITORDESCRIPTION* pInArgs, IDARG_OUT_PARSEMONITORDESCRIPTION* pOutArgs)
{
    TraceEvents(TRACE_LEVEL_VERBOSE, TRACE_DEVICE, "%!FUNC! called");
    UNREFERENCED_PARAMETER(pInArgs);

    // Return the flexible list staged by 0x30C010 (or the last 0x30C00C).
    // The EDID is still the Dell/Lenovo identity UU asked for; only the mode
    // list is overridden so arbitrary Android resolutions are exposed.
    auto list = GetParseModeList();
    pOutArgs->MonitorModeBufferOutputCount = list.count;
    pOutArgs->PreferredMonitorModeIdx = 0;
    if (pInArgs->MonitorModeBufferInputCount == 0) return STATUS_SUCCESS;
    if (pInArgs->MonitorModeBufferInputCount < list.count) return STATUS_BUFFER_TOO_SMALL;
    for (UINT i = 0; i < list.count; i++) {
        const auto& m = list.entries[i];
        pInArgs->pMonitorModes[i] = CreateIddCxMonitorMode(m.width, m.height, m.hz,
            IDDCX_MONITOR_MODE_ORIGIN_MONITORDESCRIPTOR);
    }
    return STATUS_SUCCESS;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskMonitorGetDefaultModes(IDDCX_MONITOR MonitorObject, const IDARG_IN_GETDEFAULTDESCRIPTIONMODES* pInArgs, IDARG_OUT_GETDEFAULTDESCRIPTIONMODES* pOutArgs)
{
    const auto list=WdfObjectGet_IndirectMonitorContextWrapper(MonitorObject)->snapshot();
    pOutArgs->DefaultMonitorModeBufferOutputCount=list.count;
    pOutArgs->PreferredMonitorModeIdx=0;
    if(!pInArgs->DefaultMonitorModeBufferInputCount) return STATUS_SUCCESS;
    if(pInArgs->DefaultMonitorModeBufferInputCount<list.count) return STATUS_BUFFER_TOO_SMALL;
    for(UINT i=0;i<list.count;i++){
        const auto& m=list.entries[i];
        pInArgs->pDefaultMonitorModes[i]=CreateIddCxMonitorMode(m.width,m.height,m.hz);
    }
    return STATUS_SUCCESS;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskMonitorQueryModes(IDDCX_MONITOR MonitorObject, const IDARG_IN_QUERYTARGETMODES* pInArgs, IDARG_OUT_QUERYTARGETMODES* pOutArgs)
{
    const auto list=WdfObjectGet_IndirectMonitorContextWrapper(MonitorObject)->snapshot();
    pOutArgs->TargetModeBufferOutputCount=list.count;
    if(!pInArgs->TargetModeBufferInputCount) return STATUS_SUCCESS;
    if(pInArgs->TargetModeBufferInputCount<list.count) return STATUS_BUFFER_TOO_SMALL;
    for(UINT i=0;i<list.count;i++) {
        const auto& m=list.entries[i];
        pInArgs->pTargetModes[i]=CreateIddCxTargetMode(m.width,m.height,m.hz);
    }
    return STATUS_SUCCESS;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskMonitorAssignSwapChain(IDDCX_MONITOR MonitorObject, const IDARG_IN_SETSWAPCHAIN* pInArgs)
{
    TraceEvents(TRACE_LEVEL_RESERVED7, TRACE_DEVICE, "%!FUNC! called");

    auto* pMonitorContextWrapper = WdfObjectGet_IndirectMonitorContextWrapper(MonitorObject);
    pMonitorContextWrapper->pContext->AssignSwapChain(pInArgs->hSwapChain, pInArgs->RenderAdapterLuid, pInArgs->hNextSurfaceAvailable);
    return STATUS_SUCCESS;
}

_Use_decl_annotations_
NTSTATUS IddRustDeskMonitorUnassignSwapChain(IDDCX_MONITOR MonitorObject)
{
    TraceEvents(TRACE_LEVEL_VERBOSE, TRACE_DEVICE, "%!FUNC! called");

    auto* pMonitorContextWrapper = WdfObjectGet_IndirectMonitorContextWrapper(MonitorObject);
    pMonitorContextWrapper->pContext->UnassignSwapChain();
    return STATUS_SUCCESS;
}

#pragma endregion
