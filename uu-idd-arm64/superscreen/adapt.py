from pathlib import Path
d=Path(__file__).resolve().parent
def get(name):return (d/'baseline'/name).read_text(encoding='utf-8')
def put(name,s):(d/'driver'/name).write_text(s,encoding='utf-8',newline='\n')
h=get('Driver.h').replace('#include <memory>','#include <memory>\n#include <mutex>\n#include "Modes.h"')
h=h.replace('NTSTATUS UpdateMonitorModes(PCtlMonitorModes Param);','''NTSTATUS UpdateMonitorModes(const flex::Request& request, bool prepare);
            std::mutex ioLock;''').replace('IDDCX_MONITOR m_Monitors[m_sMaxMonitorCount];','''IDDCX_MONITOR m_Monitors[m_sMaxMonitorCount];
            flex::Pending nextModes[m_sMaxMonitorCount]{};''')
put('Driver.h',h)
put('Public.h',get('Public.h')+'\n#define IOCTL_PREPARE_MODES CTL_CODE(IOCTL_CHANGER_BASE, 0x1004, METHOD_BUFFERED, FILE_READ_ACCESS | FILE_WRITE_ACCESS)\n')
s=get('Driver.cpp')
def sub(a,b,v,start=0):
 global s
 i=s.index(a,start)
 j=s.index(b,i+len(a))
 s=s[:i]+v+s[j:]
sub('    IndirectMonitorContext* pContext;', '    void Cleanup()', '''    IndirectMonitorContext* pContext;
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

''')
s=s.replace('L"GameViewer Idd Device"','L"DeskGuard Dynamic Display"').replace('L"GameViewer"','L"DeskGuard"').replace('L"GameViewer Idd Model"','L"Flex IDD"')
i=s.index('NTSTATUS IndirectDeviceContext::PlugInMonitor')
sub('    if (MonitorEDID >=', '    MonitorInfo.MonitorContainerId', '''    // A tablet has no physical EDID. Both IddCx callbacks read the same
    // per-monitor request; no restriction to the EDID of a sample desktop panel.
    UNREFERENCED_PARAMETER(MonitorEDID);
    MonitorInfo.MonitorDescription.DataSize = 0;
    MonitorInfo.MonitorDescription.pData = nullptr;

''',i)
sub('        // Tell the OS', '        Status = IddCxMonitorArrival', '''        auto* state = WdfObjectGet_IndirectMonitorContextWrapper(MonitorCreateOut.MonitorObject);
        state->publish(nextModes[ConnectorIndex].get(GetTickCount64()));
        state->pContext = new (std::nothrow) IndirectMonitorContext(MonitorCreateOut.MonitorObject);
        if (!state->pContext) {
            WdfObjectDelete(MonitorCreateOut.MonitorObject);
            return STATUS_INSUFFICIENT_RESOURCES;
        }
        IDARG_OUT_MONITORARRIVAL ArrivalOut{};
''',i)
sub('            // Create a new monitor context', '            m_Monitors[ConnectorIndex] =', '''            nextModes[ConnectorIndex].clear();
''',i)
s=s.replace('        m_Monitors[ConnectorIndex] = NULL;', '        m_Monitors[ConnectorIndex] = NULL;\n        nextModes[ConnectorIndex].clear();')
sub('NTSTATUS IndirectDeviceContext::UpdateMonitorModes(', 'IndirectMonitorContext::IndirectMonitorContext(', '''NTSTATUS IndirectDeviceContext::UpdateMonitorModes(const flex::Request& req, bool prepare)
{
    const UINT idx = req.connector;
    EARLY_RETURN_NTSTATUS(CheckIndex(idx));
    auto monitor = m_Monitors[idx];
    if (!monitor) {
        if (!prepare) return STATUS_ERROR_MONITOR_NOT_EXISTS;
        nextModes[idx].stage(req.list,GetTickCount64());
        return STATUS_SUCCESS;
    }
    auto* state=WdfObjectGet_IndirectMonitorContextWrapper(monitor);
    const auto old=state->snapshot();
    const auto& list=req.list;
    auto modes=std::unique_ptr<IDDCX_TARGET_MODE[]>(new (std::nothrow) IDDCX_TARGET_MODE[list.count]);
    if(!modes) return STATUS_INSUFFICIENT_RESOURCES;
    for(UINT i=0;i<list.count;i++) {
        const auto& m=list.entries[i];
        modes[i]=CreateIddCxTargetMode(m.width,m.height,m.hz);
    }
    IDARG_IN_UPDATEMODES update{IDDCX_UPDATE_REASON_OTHER,list.count,modes.get()};
    // Callbacks may run inside UpdateModes. Do not hold modesLock across this call.
    state->publish(list);
    const NTSTATUS status=IddCxMonitorUpdateModes(monitor,&update);
    if(!NT_SUCCESS(status)) state->publish(old);
    return status;
}

''')
i=s.index('VOID\nIddRustDeskIoDeviceControl(')
sub('    switch (IoControlCode)','    case IOCTL_CHANGER_IDD_PLUG_IN:', '''    if(!pContext || !pContext->pContext) {
        WdfRequestComplete(Request,STATUS_DEVICE_NOT_READY);
        return;
    }
    {
    std::lock_guard<std::mutex> lock(pContext->pContext->ioLock);
    switch (IoControlCode)
    {
''',i)
s=s.replace('WdfRequestRetrieveInputBuffer(Request, InputBufferLength,','WdfRequestRetrieveInputBuffer(Request, sizeof(CtlPlugOut),',1)
sub('    case IOCTL_CHANGER_IDD_UPDATE_MONITOR_MODE:', '    default:', '''    case IOCTL_PREPARE_MODES:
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
''',i)
s=s[:i]+s[i:].replace('    WdfRequestComplete(Request, Status);','    }\n    WdfRequestComplete(Request, Status);',1)
i=s.index('NTSTATUS IddRustDeskMonitorGetDefaultModes(')
sub('{\n','_Use_decl_annotations_\nNTSTATUS IddRustDeskMonitorAssignSwapChain', '''{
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

''',i)
put('Driver.cpp',s)
put('GameViewerIddDriver.inf',get('GameViewerIddDriver.inf').replace('1.1.0.0','1.2.0.0').replace('ManufacturerName="GameViewer"','ManufacturerName="DeskGuard"').replace('"GameViewer Virtual Display Adapter"','"DeskGuard Flex Virtual Display"'))
