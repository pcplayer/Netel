unit Netel.AudioProcessing;

interface

uses
  System.SysUtils, Winapi.Windows, Netel.Voice.Intf;

type
  TAudioProcessor = class(TInterfacedObject, IAudioProcessor)
  private
    FLibrary: HMODULE;
    FHandle: Pointer;
    FEffects: TVoiceEffects;
    FCreate: function(ARate, AChannels: Integer): Pointer; cdecl;
    FDestroy: procedure(AHandle: Pointer); cdecl;
    FEcho, FNoise, FGain, FDelay: function(AHandle: Pointer; AValue: Integer): Integer; cdecl;
    FRender, FCapture: function(AHandle: Pointer; APcm: PSmallInt; ACount: Integer): Integer; cdecl;
    procedure Disable;
  public
    constructor Create;
    destructor Destroy; override;
    function Active: Boolean;
    function Effects: TVoiceEffects;
    procedure Toggle(AAction: TVoiceAction);
    procedure ProcessRender(const ABlock: TVoiceBlock);
    procedure ProcessCapture(var ABlock: TVoiceBlock; ADelayMs: Integer);
  end;

function LoadAudioLibrary(const AFile: string): HMODULE;

implementation

{作用：仅从应用目录装入音频库。使用位置：Win64 音频适配层。
 实现方法：限制依赖查找范围，缺库时返回零。写入时间：2026-12-11 21:29。}
function LoadAudioLibrary(const AFile: string): HMODULE;
const
  SEARCH_DLL_DIR_AND_SYSTEM32 = $00000900;
var
  APrevious, AIgnored: DWORD;
begin
  Result := 0;
  // 仅在当前线程屏蔽加载错误框，避免阻塞挂断及程序退出。
  if not SetThreadErrorMode(GetThreadErrorMode or SEM_FAILCRITICALERRORS, APrevious) then
    Exit;
  try
    try
      Result := LoadLibraryEx(PChar(ExtractFilePath(ParamStr(0)) + AFile), 0,
        SEARCH_DLL_DIR_AND_SYSTEM32);
    except
      // DLL 初始化抛出的可捕获异常与加载返回零采用相同的降级路径。
      on AError: Exception do
        Result := 0;
    end;
  finally
    SetThreadErrorMode(APrevious, AIgnored);
  end;
end;

{作用：为本轮通话选择可选处理节点。使用位置：音频线程启动。
 实现方法：所有导出齐全才启用，任何初始化失败均旁路。写入时间：2026-12-11 21:29。}
constructor TAudioProcessor.Create;
begin
  inherited Create;
  FLibrary := LoadAudioLibrary('NetelAudio.dll');
  if FLibrary = 0 then
    Exit;
  FCreate := GetProcAddress(FLibrary, 'APM_Create');
  FDestroy := GetProcAddress(FLibrary, 'APM_Destroy');
  FEcho := GetProcAddress(FLibrary, 'APM_SetEchoCancellation');
  FNoise := GetProcAddress(FLibrary, 'APM_SetNoiseSuppression');
  FGain := GetProcAddress(FLibrary, 'APM_SetGainControl');
  FDelay := GetProcAddress(FLibrary, 'APM_SetStreamDelayMs');
  FRender := GetProcAddress(FLibrary, 'APM_ProcessRender');
  FCapture := GetProcAddress(FLibrary, 'APM_ProcessCapture');
  if Assigned(FCreate) and Assigned(FDestroy) and Assigned(FEcho) and
    Assigned(FNoise) and Assigned(FGain) and Assigned(FDelay) and
    Assigned(FRender) and Assigned(FCapture) then
  begin
    FHandle := FCreate(VOICE_RATE, 1);
    if Active and ((FEcho(FHandle, 1) <> 0) or (FNoise(FHandle, 1) <> 0) or
      (FGain(FHandle, 0) <> 0)) then
      Disable;
    if Active then
      FEffects := [vaEcho, vaNoise];
  end;
end;

{作用：返回已生效的处理项。使用位置：音频状态快照。
 实现方法：只报告 DLL 成功接受的设置。写入时间：2026-12-11 23:26。}
function TAudioProcessor.Effects: TVoiceEffects;
begin
  Result := FEffects;
end;

{作用：切换单项处理。使用位置：音频线程块间。
 实现方法：仅调用对应导出，失败时保持原始语音传输。写入时间：2026-12-11 23:26。}
procedure TAudioProcessor.Toggle(AAction: TVoiceAction);
var
  AEnable, AResult: Integer;
begin
  if not Active or not (AAction in [vaEcho, vaNoise, vaGain]) then
    Exit;
  AEnable := Ord(not (AAction in FEffects));
  case AAction of
    vaEcho: AResult := FEcho(FHandle, AEnable);
    vaNoise: AResult := FNoise(FHandle, AEnable);
    vaGain: AResult := FGain(FHandle, AEnable);
  else
    Exit;
  end;
  if AResult <> 0 then
    Disable
  else if AEnable = 1 then
    Include(FEffects, AAction)
  else
    Exclude(FEffects, AAction);
end;

{作用：查询是否已启用处理。使用位置：音频循环。
 实现方法：句柄仅由音频线程维护。写入时间：2026-12-11 21:29。}
function TAudioProcessor.Active: Boolean;
begin
  Result := Assigned(FHandle);
end;

{作用：旁路异常节点。使用位置：处理失败或结束。
 实现方法：在卸载 DLL 前释放本次句柄。写入时间：2026-12-11 21:29。}
procedure TAudioProcessor.Disable;
begin
  if Active then
    FDestroy(FHandle);
  FHandle := nil;
  FEffects := [];
end;

{作用：释放可选库。使用位置：音频线程退出。
 实现方法：先销毁实例再释放模块引用。写入时间：2026-12-11 21:29。}
destructor TAudioProcessor.Destroy;
begin
  Disable;
  if FLibrary <> 0 then
    FreeLibrary(FLibrary);
  inherited Destroy;
end;

{作用：提交播放参考。使用位置：设备写入后。
 实现方法：每次提交实际播放的一块。写入时间：2026-12-11 21:29。}
procedure TAudioProcessor.ProcessRender(const ABlock: TVoiceBlock);
begin
  if Active and (FRender(FHandle, @ABlock[0], VOICE_BLOCK) <> 0) then
    Disable;
end;

{作用：处理麦克风信号。使用位置：编码前。
 实现方法：使用副本保证失败时仍传输原 PCM。写入时间：2026-12-11 21:29。}
procedure TAudioProcessor.ProcessCapture(var ABlock: TVoiceBlock; ADelayMs: Integer);
var
  ACopy: TVoiceBlock;
begin
  if not Active then
    Exit;
  ACopy := ABlock;
  if (FDelay(FHandle, ADelayMs) = 0) and (FCapture(FHandle, @ACopy[0], VOICE_BLOCK) = 0) then
    ABlock := ACopy
  else
    Disable;
end;

end.
