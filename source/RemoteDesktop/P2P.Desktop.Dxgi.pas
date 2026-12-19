unit P2P.Desktop.Dxgi;

interface

uses
  System.Types, System.SysUtils, Winapi.Windows, Winapi.DXGI1_2, Winapi.D3D11,
  P2P.Desktop.Types;

type
  TDesktopDxgiCapture = class
  private
    FDevice: ID3D11Device;
    FContext: ID3D11DeviceContext;
    FDuplication: IDXGIOutputDuplication;
    FStaging: ID3D11Texture2D;
    FWidth, FHeight: Integer;
    FFrameId: UInt64;
    FNeedsBaseline: Boolean;
    FMetadata: TBytes;
    procedure ConfigureReadback(const ATexture: ID3D11Texture2D);
    function ReadRegions(AMetadataBytes: Cardinal; out ARegions: TArray<TRect>): Boolean;
    procedure ReadPixels(const ATexture: ID3D11Texture2D;
      const ARegions: TArray<TRect>; var AFrame: TDesktopFrame);
  public
    constructor Create(AMonitor: HMONITOR);
    function Capture(ATimeoutMs: Cardinal; out AFrame: TDesktopFrame): Boolean;
  end;

implementation

uses
  System.Win.ComObj, Winapi.DXGI, Winapi.DxgiFormat, Winapi.DxgiType,
  Winapi.D3DCommon, Winapi.MultiMon;

const
  DESKTOP_MAX_METADATA = DESKTOP_MAX_RECTS * SizeOf(TDXGIOutduplMoveRect);
  DXGI_ERROR_WAIT_TIMEOUT = HRESULT($887A0027);

{作用：在指定显示器所属适配器上创建 DXGI 复制实例。
 使用位置：捕获所有者线程启动时。
 实现方法：按 HMONITOR 查找输出，使用同一适配器建立 D3D 设备。
 写入时间：2026-12-08 01:20。}
constructor TDesktopDxgiCapture.Create(AMonitor: HMONITOR);
var
  AFactory: IDXGIFactory1;
  AAdapter: IDXGIAdapter1;
  AOutput: IDXGIOutput;
  AOutput1: IDXGIOutput1;
  AOutputDesc: TDXGIOutputDesc;
  ADupDesc: TDXGIOutduplDesc;
  ALevel: D3D_FEATURE_LEVEL;
  AAdapterIndex, AOutputIndex: Cardinal;
  AStatus: HRESULT;
begin
  inherited Create;
  if AMonitor = 0 then
    AMonitor := MonitorFromPoint(Point(0, 0), MONITOR_DEFAULTTOPRIMARY);
  OleCheck(CreateDXGIFactory1(IID_IDXGIFactory1, AFactory));
  AAdapterIndex := 0;
  while True do
  begin
    AStatus := AFactory.EnumAdapters1(AAdapterIndex, AAdapter);
    if AStatus = DXGI_ERROR_NOT_FOUND then
      Break;
    OleCheck(AStatus);
    AOutputIndex := 0;
    while True do
    begin
      AStatus := AAdapter.EnumOutputs(AOutputIndex, AOutput);
      if AStatus = DXGI_ERROR_NOT_FOUND then
        Break;
      OleCheck(AStatus);
      OleCheck(AOutput.GetDesc(AOutputDesc));
      if AOutputDesc.AttachedToDesktop and (AOutputDesc.Monitor = AMonitor) then
      begin
        OleCheck(AOutput.QueryInterface(IID_IDXGIOutput1, AOutput1));
        OleCheck(D3D11CreateDevice(AAdapter, D3D_DRIVER_TYPE_UNKNOWN, 0,
          D3D11_CREATE_DEVICE_BGRA_SUPPORT, nil, 0, D3D11_SDK_VERSION,
          FDevice, ALevel, FContext));
        OleCheck(AOutput1.DuplicateOutput(FDevice, FDuplication));
        FDuplication.GetDesc(ADupDesc);
        if ADupDesc.Rotation <> DXGI_MODE_ROTATION_IDENTITY then
          raise ENotSupportedException.Create('Rotated display capture is not implemented');
        FNeedsBaseline := True;
        Exit;
      end;
      Inc(AOutputIndex);
    end;
    Inc(AAdapterIndex);
  end;
  raise EArgumentException.Create('DXGI did not find the selected display');
end;

{作用：按 DXGI 输出尺寸准备可重复使用的读回纹理。
 使用位置：获取桌面纹理后。
 实现方法：验证像素格式和上限，同尺寸复用，重建时强制建立新基线。
 写入时间：2026-12-08 01:20。}
procedure TDesktopDxgiCapture.ConfigureReadback(const ATexture: ID3D11Texture2D);
var
  ADesc: TD3D11_TEXTURE2D_DESC;
begin
  ATexture.GetDesc(ADesc);
  if (ADesc.Format <> DXGI_FORMAT_B8G8R8A8_UNORM) or
    not DesktopSizeValid(ADesc.Width, ADesc.Height) then
    raise ENotSupportedException.Create('DXGI surface format or dimensions are unsupported');
  if Assigned(FStaging) and (ADesc.Width = Cardinal(FWidth)) and
    (ADesc.Height = Cardinal(FHeight)) then
    Exit;
  ADesc.Usage := D3D11_USAGE_STAGING;
  ADesc.BindFlags := 0;
  ADesc.CPUAccessFlags := D3D11_CPU_ACCESS_READ;
  ADesc.MiscFlags := 0;
  FNeedsBaseline := True;
  OleCheck(FDevice.CreateTexture2D(ADesc, nil, FStaging));
  FWidth := ADesc.Width;
  FHeight := ADesc.Height;
end;

{作用：读取 DXGI 提供的可变矩形。
 使用位置：已有基线且本帧含变化元数据时。
 实现方法：取移动目的区与脏区，当数量或面积超预算时请求全幅。
 写入时间：2026-12-08 01:20。}
function TDesktopDxgiCapture.ReadRegions(AMetadataBytes: Cardinal;
  out ARegions: TArray<TRect>): Boolean;
var
  AMoveBytes, ADirtyBytes: Cardinal;
  AMoveCount, ADirtyCount, AIndex, ARemaining, ABytes: Integer;
  ARect: TRect;
begin
  Result := False;
  if (AMetadataBytes < SizeOf(TRect)) or (AMetadataBytes > DESKTOP_MAX_METADATA) then
    Exit;
  if Cardinal(Length(FMetadata)) < AMetadataBytes then
    SetLength(FMetadata, AMetadataBytes);
  OleCheck(FDuplication.GetFrameMoveRects(AMetadataBytes,
    PDXGIOutduplMoveRect(@FMetadata[0])^, AMoveBytes));
  if (AMoveBytes > AMetadataBytes) or (AMoveBytes mod SizeOf(TDXGIOutduplMoveRect) <> 0) then
    Exit;
  ADirtyBytes := 0;
  if AMoveBytes < AMetadataBytes then
    OleCheck(FDuplication.GetFrameDirtyRects(AMetadataBytes - AMoveBytes,
      PRect(@FMetadata[AMoveBytes])^, ADirtyBytes));
  if (ADirtyBytes > AMetadataBytes - AMoveBytes) or (ADirtyBytes mod SizeOf(TRect) <> 0) then
    Exit;
  AMoveCount := AMoveBytes div SizeOf(TDXGIOutduplMoveRect);
  ADirtyCount := ADirtyBytes div SizeOf(TRect);
  if (AMoveCount + ADirtyCount = 0) or (AMoveCount + ADirtyCount > DESKTOP_MAX_RECTS) then
    Exit;
  SetLength(ARegions, AMoveCount + ADirtyCount);
  for AIndex := 0 to AMoveCount - 1 do
    ARegions[AIndex] := PDXGIOutduplMoveRect(
      @FMetadata[AIndex * SizeOf(TDXGIOutduplMoveRect)])^.DestinationRect;
  for AIndex := 0 to ADirtyCount - 1 do
    ARegions[AMoveCount + AIndex] := PRect(@FMetadata[Integer(AMoveBytes) +
      AIndex * SizeOf(TRect)])^;
  ARemaining := FWidth * FHeight * DESKTOP_PIXEL_BYTES;
  for ARect in ARegions do
  begin
    ABytes := DesktopRectBytes(ARect, FWidth, FHeight);
    if (ABytes = 0) or (ABytes > ARemaining) then
      Exit;
    Dec(ARemaining, ABytes);
  end;
  Result := True;
end;

{作用：将需要更新的 GPU 区域读回为紧凑 BGRA 数据。
 使用位置：捕获持有当前 DXGI 帧期间。
 实现方法：按矩形发起局部复制，一次映射并按 RowPitch 拷取其有效行。
 写入时间：2026-12-08 01:20。}
procedure TDesktopDxgiCapture.ReadPixels(const ATexture: ID3D11Texture2D;
  const ARegions: TArray<TRect>; var AFrame: TDesktopFrame);
var
  ARect: TRect;
  ABox: TD3D11_BOX;
  AMapped: D3D11_MAPPED_SUBRESOURCE;
  AIndex, ARow, ARowBytes: Integer;
  ASource: PByte;
begin
  if (Length(ARegions) = 1) and (ARegions[0] = Rect(0, 0, FWidth, FHeight)) then
    FContext.CopyResource(FStaging, ATexture)
  else
    for ARect in ARegions do
    begin
      ABox.left := ARect.Left;
      ABox.top := ARect.Top;
      ABox.front := 0;
      ABox.right := ARect.Right;
      ABox.bottom := ARect.Bottom;
      ABox.back := 1;
      FContext.CopySubresourceRegion(FStaging, 0, ARect.Left, ARect.Top, 0,
        ATexture, 0, @ABox);
    end;
  OleCheck(FContext.Map(FStaging, 0, D3D11_MAP_READ, 0, AMapped));
  try
    SetLength(AFrame.Updates, Length(ARegions));
    for AIndex := 0 to High(ARegions) do
    begin
      ARect := ARegions[AIndex];
      AFrame.Updates[AIndex].Bounds := ARect;
      ARowBytes := ARect.Width * DESKTOP_PIXEL_BYTES;
      SetLength(AFrame.Updates[AIndex].Pixels, ARowBytes * ARect.Height);
      ASource := PByte(AMapped.pData) + (NativeInt(ARect.Top) * NativeInt(AMapped.RowPitch) +
        ARect.Left * DESKTOP_PIXEL_BYTES);
      for ARow := 0 to ARect.Height - 1 do
      begin
        Move(ASource^, AFrame.Updates[AIndex].Pixels[ARow * ARowBytes], ARowBytes);
        Inc(ASource, AMapped.RowPitch);
      end;
    end;
  finally
    FContext.Unmap(FStaging, 0);
  end;
end;

{作用：输出当前桌面的基线或增量。
 使用位置：捕获线程定时调用，DXGI 失效时由调用者重建实例。
 实现方法：超时无更新，成功取得的帧始终归还，复制失败后重建基线。
 写入时间：2026-12-08 01:20。}
function TDesktopDxgiCapture.Capture(ATimeoutMs: Cardinal; out AFrame: TDesktopFrame): Boolean;
var
  AStatus: HRESULT;
  AInfo: DXGI_OUTDUPL_FRAME_INFO;
  AResource: IDXGIResource;
  ATexture: ID3D11Texture2D;
  ARegions: TArray<TRect>;
  AUpdate: TDesktopFrame;
begin
  AFrame := Default(TDesktopFrame);
  AStatus := FDuplication.AcquireNextFrame(ATimeoutMs, AInfo, AResource);
  if AStatus = DXGI_ERROR_WAIT_TIMEOUT then
    Exit(False);
  OleCheck(AStatus);
  try
    try
      if not FNeedsBaseline and (AInfo.TotalMetadataBufferSize = 0) and
        (AInfo.AccumulatedFrames = 0) then
        Exit(False);
      OleCheck(AResource.QueryInterface(IID_ID3D11Texture2D, ATexture));
      ConfigureReadback(ATexture);
      AUpdate := Default(TDesktopFrame);
      AUpdate.Width := FWidth;
      AUpdate.Height := FHeight;
      AUpdate.FrameId := FFrameId + 1;
      if FNeedsBaseline or not ReadRegions(AInfo.TotalMetadataBufferSize, ARegions) then
        ARegions := [Rect(0, 0, FWidth, FHeight)]
      else
        AUpdate.BaseFrameId := FFrameId;
      ReadPixels(ATexture, ARegions, AUpdate);
    finally
      ATexture := nil;
      AResource := nil;
      OleCheck(FDuplication.ReleaseFrame);
    end;
  except
    FNeedsBaseline := True;
    raise;
  end;
  FFrameId := AUpdate.FrameId;
  FNeedsBaseline := False;
  AFrame := AUpdate;
  Result := True;
end;

end.
