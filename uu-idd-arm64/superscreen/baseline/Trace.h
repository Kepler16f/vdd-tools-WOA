#pragma once

//
// WPP software tracing is replaced by no-ops for the standalone ARM64 build.
// The protocol/behaviour of the driver is unchanged; only trace logging is dropped.
//

#define WPP_INIT_TRACING(...) ((void)0)
#define WPP_CLEANUP(...) ((void)0)
#define TraceEvents(level, flags, ...) ((void)0)
#define Trace(level, ...) ((void)0)

#define MYDRIVER_TRACING_ID L"Microsoft\\UMDF2.25\\IddSampleDriver v1.0"
