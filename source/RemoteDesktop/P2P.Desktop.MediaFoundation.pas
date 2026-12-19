unit P2P.Desktop.MediaFoundation;

interface

uses Winapi.Windows;

// Windows SDK: mfobjects.h, mftransform.h and mfapi.h. Reserved methods
// preserve COM slot order and are never called by the desktop codec.
type
  IMFAttributes = interface(IUnknown)
    procedure SlotGetItem; stdcall;
    procedure SlotGetItemType; stdcall;
    procedure SlotCompareItem; stdcall;
    procedure SlotCompare; stdcall;
    function GetUINT32(const AKey: TGUID; out AValue: Cardinal): HRESULT; stdcall;
    function GetUINT64(const AKey: TGUID; out AValue: UInt64): HRESULT; stdcall;
    procedure SlotGetDouble; stdcall;
    function GetGUID(const AKey: TGUID; out AValue: TGUID): HRESULT; stdcall;
    procedure SlotGetStringLength; stdcall;
    procedure SlotGetString; stdcall;
    procedure SlotGetAllocatedString; stdcall;
    procedure SlotGetBlobSize; stdcall;
    procedure SlotGetBlob; stdcall;
    procedure SlotGetAllocatedBlob; stdcall;
    procedure SlotGetUnknown; stdcall;
    procedure SlotSetItem; stdcall;
    procedure SlotDeleteItem; stdcall;
    procedure SlotDeleteAllItems; stdcall;
    function SetUINT32(const AKey: TGUID; AValue: Cardinal): HRESULT; stdcall;
    function SetUINT64(const AKey: TGUID; AValue: UInt64): HRESULT; stdcall;
    procedure SlotSetDouble; stdcall;
    function SetGUID(const AKey: TGUID; const AValue: TGUID): HRESULT; stdcall;
    procedure SlotSetString; stdcall;
    procedure SlotSetBlob; stdcall;
    procedure SlotSetUnknown; stdcall;
    procedure SlotLockStore; stdcall;
    procedure SlotUnlockStore; stdcall;
    procedure SlotGetCount; stdcall;
    procedure SlotGetItemByIndex; stdcall;
    procedure SlotCopyAllItems; stdcall;
  end;

  IMFMediaBuffer = interface(IUnknown)
    function Lock(out AData: PByte; ACapacity, AUsed: PCardinal): HRESULT; stdcall;
    function Unlock: HRESULT; stdcall;
    procedure SlotGetCurrentLength; stdcall;
    function SetCurrentLength(ALength: Cardinal): HRESULT; stdcall;
  end;

  IMFSample = interface(IMFAttributes)
    procedure SlotGetSampleFlags; stdcall;
    procedure SlotSetSampleFlags; stdcall;
    function GetSampleTime(out ATime: Int64): HRESULT; stdcall;
    function SetSampleTime(ATime: Int64): HRESULT; stdcall;
    procedure SlotGetSampleDuration; stdcall;
    function SetSampleDuration(ATime: Int64): HRESULT; stdcall;
    procedure SlotGetBufferCount; stdcall;
    procedure SlotGetBufferByIndex; stdcall;
    function ConvertToContiguousBuffer(out ABuffer: IMFMediaBuffer): HRESULT; stdcall;
    function AddBuffer(const ABuffer: IMFMediaBuffer): HRESULT; stdcall;
  end;

  TMftOutputInfo = record
    Flags, Size, Alignment: Cardinal;
  end;

  TMftOutput = record
    StreamId: Cardinal;
    Sample: IMFSample;
    Status: Cardinal;
    Events: IUnknown;
  end;

  IMFTransform = interface(IUnknown)
    ['{BF94C121-5B05-4E6F-8000-BA598961414D}']
    procedure SlotGetStreamLimits; stdcall;
    procedure SlotGetStreamCount; stdcall;
    procedure SlotGetStreamIDs; stdcall;
    procedure SlotGetInputStreamInfo; stdcall;
    function GetOutputStreamInfo(AId: Cardinal; out AInfo: TMftOutputInfo): HRESULT; stdcall;
    function GetAttributes(out AAttributes: IMFAttributes): HRESULT; stdcall;
    procedure SlotGetInputStreamAttributes; stdcall;
    procedure SlotGetOutputStreamAttributes; stdcall;
    procedure SlotDeleteInputStream; stdcall;
    procedure SlotAddInputStreams; stdcall;
    procedure SlotGetInputAvailableType; stdcall;
    function GetOutputAvailableType(AId, AIndex: Cardinal; out AType: IMFAttributes): HRESULT; stdcall;
    function SetInputType(AId: Cardinal; const AType: IMFAttributes; AFlags: Cardinal): HRESULT; stdcall;
    function SetOutputType(AId: Cardinal; const AType: IMFAttributes; AFlags: Cardinal): HRESULT; stdcall;
    procedure SlotGetInputCurrentType; stdcall;
    function GetOutputCurrentType(AId: Cardinal; out AType: IMFAttributes): HRESULT; stdcall;
    procedure SlotGetInputStatus; stdcall;
    procedure SlotGetOutputStatus; stdcall;
    procedure SlotSetOutputBounds; stdcall;
    procedure SlotProcessEvent; stdcall;
    function ProcessMessage(AMessage: Cardinal; AParameter: NativeUInt): HRESULT; stdcall;
    function ProcessInput(AId: Cardinal; const ASample: IMFSample; AFlags: Cardinal): HRESULT; stdcall;
    function ProcessOutput(AFlags, ACount: Cardinal; var AOutput: TMftOutput;
      out AStatus: Cardinal): HRESULT; stdcall;
  end;

const
  CLSID_H264_ENCODER: TGUID = '{6CA50344-051A-4DED-9779-A43305165E35}';
  CLSID_H264_DECODER: TGUID = '{62CE7E72-4C71-4D20-B15D-452831A87D9D}';
  MF_VIDEO: TGUID = '{73646976-0000-0010-8000-00AA00389B71}';
  MF_NV12: TGUID = '{3231564E-0000-0010-8000-00AA00389B71}';
  MF_H264: TGUID = '{34363248-0000-0010-8000-00AA00389B71}';
  MF_MAJOR: TGUID = '{48EBA18E-F8C9-4687-BF11-0A74C9F96A8F}';
  MF_SUBTYPE: TGUID = '{F7E34C9A-42E8-4714-B74B-CB29D72C35E5}';
  MF_SIZE: TGUID = '{1652C33D-D6B2-4012-B834-72030849A37D}';
  MF_RATE: TGUID = '{C459A2E8-3D2C-4E44-B132-FEE5156C7BB0}';
  MF_ASPECT: TGUID = '{C6376A1E-8D0A-4027-BE45-6D9A0AD39BB9}';
  MF_INTERLACE: TGUID = '{E2724BB8-E676-4806-B4B2-A8D6EFB44CCD}';
  MF_BITRATE: TGUID = '{20332624-FB0D-4D9E-BD0D-CBF6786C102E}';
  MF_PROFILE: TGUID = '{AD76A80B-2D5C-4E0B-B375-64E520137036}';
  MF_LOW_LATENCY: TGUID = '{9C27891A-ED7A-40E1-88E8-B22727A024EE}';
  MF_NEED_INPUT = HRESULT($C00D6D72);
  MF_STREAM_CHANGE = HRESULT($C00D6D61);
  MF_NO_MORE_TYPES = HRESULT($C00D36B9);
  MFT_PROVIDES_SAMPLES = $100;
  MFT_BEGIN_STREAMING = $10000000;
  MFT_START_OF_STREAM = $10000003;
  MF_VERSION = $00020070;
  MF_PROGRESSIVE = 2;
  H264_BASELINE_PROFILE = 66;

function MFStartup(AVersion, AFlags: Cardinal): HRESULT; stdcall; external 'mfplat.dll' delayed;
function MFShutdown: HRESULT; stdcall; external 'mfplat.dll' delayed;
function MFCreateMediaType(out AType: IMFAttributes): HRESULT; stdcall; external 'mfplat.dll' delayed;
function MFCreateSample(out ASample: IMFSample): HRESULT; stdcall; external 'mfplat.dll' delayed;
function MFCreateAlignedMemoryBuffer(ASize, AAlignment: Cardinal;
  out ABuffer: IMFMediaBuffer): HRESULT; stdcall; external 'mfplat.dll' delayed;

implementation

end.
