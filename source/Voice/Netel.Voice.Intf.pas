unit Netel.Voice.Intf;

interface

uses
  System.SysUtils;

const
  VOICE_RATE = 48000;
  VOICE_BLOCK = 480;
  VOICE_SAMPLES = VOICE_BLOCK * 2;
  VOICE_MAX_PACKET = 400;
  VOICE_BITRATE = 24000;

type
  TVoiceBlock = array[0..VOICE_BLOCK - 1] of SmallInt;
  TVoiceFrame = array[0..1] of TVoiceBlock;
  TVoiceState = (vsIdle, vsCalling, vsIncoming, vsAnswering, vsConnected);
  TVoiceAction = (vaCall, vaAccept, vaReject, vaHangUp, vaEcho, vaNoise, vaGain, vaGroup, vaFloor, vaLeaveGroup);
  TVoiceEffects = set of vaEcho..vaGain;
  TVoiceAudioStatus = record
    Ready, Available: Boolean;
    Effects: TVoiceEffects;
    DelayMs: Integer;
  end;
  TVoiceNotice = record
    Peer, CallId, Text: string;
    GroupTitle, Floor, Speaker: string;
    GroupCall, Speaking: Boolean;
    State: TVoiceState;
    Audio: TVoiceAudioStatus;
  end;
  TVoiceNotify = procedure(const ANotice: TVoiceNotice) of object;
  TVoiceCommand = procedure(AAction: TVoiceAction; const APeer, ACallId: string) of object;

  // 单个音频线程创建、使用及释放。所有 PCM 均为 48 kHz 单声道。
  IVoiceAudioDevice = interface
    procedure Open;
    procedure WaitForAudio;
    function Capture(out ABlock: TVoiceBlock; out ADelayMs: Integer): Boolean;
    function CanRender: Boolean;
    procedure Render(const ABlock: TVoiceBlock);
  end;

  // Optional playback capability. Read only on the audio owner thread.
  IVoiceRenderDrain = interface
    ['{EAAEA747-14F1-4E39-B134-D05DC46E76E7}']
    function RenderPending: Boolean;
  end;

  IAudioProcessor = interface
    procedure ProcessRender(const ABlock: TVoiceBlock);
    procedure ProcessCapture(var ABlock: TVoiceBlock; ADelayMs: Integer);
    function Active: Boolean;
    function Effects: TVoiceEffects;
    procedure Toggle(AAction: TVoiceAction);
  end;

  IVoiceCodec = interface
    function Encode(const AFrame: TVoiceFrame): TBytes;
    procedure Decode(const APacket: TBytes; out AFrame: TVoiceFrame);
  end;

  IVoicePlatformFactory = interface
    function CreateAudioDevice: IVoiceAudioDevice;
    function CreateAudioProcessor: IAudioProcessor;
    function CreateAudioCodec: IVoiceCodec;
  end;

  // 所有控制方法只在通讯线程调用。
  IVoiceService = interface
    procedure Call(const APeer: string);
    procedure Accept(const ACallId: string);
    procedure Reject(const ACallId: string);
    procedure HangUp(const ACallId: string);
    procedure Toggle(const ACallId: string; AAction: TVoiceAction);
    procedure Group(const AGroup: string);
    procedure Floor(const ACall, AFloor: string);
    procedure LeaveGroup(const ACall: string);
    procedure Pump;
    function Snapshot: TVoiceNotice;
  end;

implementation

end.
