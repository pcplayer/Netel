unit P2P.Rpc.Server;

interface

uses
  System.TypInfo,
  mormot.core.interfaces;

type
  TP2PRpcServer = class
  private
    FService: IInterface;
    FFactory: TInterfaceFactory;
  public
    constructor Create(AServiceType: PTypeInfo; const AService: IInterface);
    function HandleRequest(const ARequest: string): string;
  end;

implementation

uses
  System.SysUtils,
  System.JSON,
  mormot.core.base,
  mormot.core.unicode,
  mormot.core.json,
  mormot.core.text,
  mormot.core.rtti;



{作用：绑定服务。使用位置：Demo 组装。
 实现方法：校验传入实现并保留指定接口及元数据。写入时间：2026-11-23 18:41。}
constructor TP2PRpcServer.Create(AServiceType: PTypeInfo; const AService: IInterface);
begin
  inherited Create;
  if not Assigned(AServiceType) or (AServiceType^.Kind <> tkInterface) then
    raise EArgumentException.Create('Expected an RPC interface type');
  if not Supports(AService, GetTypeData(AServiceType)^.Guid, FService) then
    raise EIntfCastError.Create('Service does not implement the RPC interface');
  FFactory := TInterfaceFactory.Get(PRttiInfo(AServiceType));
end;

{作用：执行请求并返回响应。使用位置：服务端传输入口。
 实现方法：解析 JSON 信封并按接口元数据调用服务。写入时间：2026-11-23 16:55。}
function TP2PRpcServer.HandleRequest(const ARequest: string): string;
var
  ARequestJson: TJSONValue;
  AMethod: PInterfaceMethod;
  AParams: RawUtf8;
  AExecutor: TInterfaceMethodExecute;
  AWriter: TJsonWriter;
  ABuffer: TTextWriterStackBuffer;
begin
  ARequestJson := TJSONObject.ParseJSONValue(ARequest);
  try
    if not (ARequestJson is TJSONObject) then
      raise Exception.Create('Expected a JSON request object');
    if ARequestJson.GetValue<string>('jsonrpc') <> '2.0' then
      raise Exception.Create('Expected JSON-RPC 2.0');
    AMethod := FFactory.FindMethod(StringToUtf8(ARequestJson.GetValue<string>('method')));
    if not Assigned(AMethod) then
      raise Exception.Create('Unknown method');
    AParams := StringToUtf8(ARequestJson.GetValue<TJSONArray>('params').ToJSON);
    AExecutor := TInterfaceMethodExecute.Create(FFactory, AMethod, []);
    try
      AWriter := TJsonWriter.CreateOwnedStream(ABuffer);
      try
        if not AExecutor.ExecuteJson([Pointer(FService)], Pointer(AParams), AWriter) then
          raise Exception.Create('Interface execution failed');
        Result := '{"jsonrpc":"2.0","id":' +
          IntToStr(ARequestJson.GetValue<Integer>('id')) +
          ',"result":[' + Utf8ToString(AWriter.Text) + ']}';
      finally
        AWriter.Free;
      end;
    finally
      AExecutor.Free;
    end;
  finally
    ARequestJson.Free;
  end;
end;

end.

