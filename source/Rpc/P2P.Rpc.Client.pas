unit P2P.Rpc.Client;

interface

uses
  mormot.core.base,
  mormot.core.interfaces;

type
  TRpcClientExchange = function(const ARequest: string): string of object;

  TP2PRpcClient = class
  private
    FExchange: TRpcClientExchange;

    function Invoke(const AMethod: TInterfaceMethod; const AParams: RawUtf8;
      AResult, AErrorMsg: PRawUtf8; AFakeID: PInterfacedObjectFakeID;
      AServiceCustomAnswer: PServiceCustomAnswer): Boolean;
  public
    constructor Create(const AExchange: TRpcClientExchange);
    function CreateProxy<T: IInterface>: T;
  end;

implementation

uses
  System.SysUtils,
  System.JSON,
  System.TypInfo,
  System.SyncObjs,
  mormot.core.unicode,
  mormot.core.json,
  mormot.core.rtti;

var
  GRequestId: Integer;

{作用：设置客户端传输入口。使用位置：Demo 组装。
 实现方法：保留字符串交换入口。写入时间：2026-11-23 18:41。}
constructor TP2PRpcClient.Create(const AExchange: TRpcClientExchange);
begin
  inherited Create;
  FExchange := AExchange;
end;

{作用：创建指定类型的代理。使用位置：应用组装。
 实现方法：用接口 RTTI 生成代理，客户端对象须比代理存活更久。
 写入时间：2026-11-24 09:00。}
function TP2PRpcClient.CreateProxy<T>: T;
begin
  if PTypeInfo(TypeInfo(T))^.Kind <> tkInterface then
    raise EArgumentException.Create('Expected an RPC interface type');
  TInterfacedObjectFake.Create(TInterfaceFactory.Get(PRttiInfo(TypeInfo(T))),
    nil, [], Invoke, nil).Get(Result);
end;

{作用：发送请求并接收响应。使用位置：接口代理回调。
 实现方法：通过字符串交换入口取得响应，解包后交还代理。写入时间：2026-11-23 16:55。}
function TP2PRpcClient.Invoke(const AMethod: TInterfaceMethod; const AParams: RawUtf8;
  AResult, AErrorMsg: PRawUtf8; AFakeID: PInterfacedObjectFakeID;
  AServiceCustomAnswer: PServiceCustomAnswer): Boolean;
var
  AId: Integer;
  ARequest: string;
  AResponse: string;
  AResponseJson: TJSONValue;
  AResultJson: TJSONValue;
begin
  AId := TInterlocked.Increment(GRequestId);
  ARequest := '{"jsonrpc":"2.0","id":' + IntToStr(AId) +
    ',"method":' + Utf8ToString(QuotedStrJson(AMethod.Uri)) + ',"params":[' + Utf8ToString(AParams) + ']}';
  AResponse := FExchange(ARequest);
  AResponseJson := TJSONObject.ParseJSONValue(AResponse);
  try
    if not (AResponseJson is TJSONObject) then
      raise Exception.Create('Expected a JSON response object');
    if (AResponseJson.GetValue<string>('jsonrpc') <> '2.0') or
       (AResponseJson.GetValue<Integer>('id') <> AId) then
      raise Exception.Create('Unexpected response');
    if Assigned(AResponseJson.FindValue('error')) then
      raise EInvalidOpException.Create(AResponseJson.GetValue<string>('error.message'));
    AResultJson := TJSONObject(AResponseJson).GetValue('result');
    if not (AResultJson is TJSONArray) then
      raise EInvalidOpException.Create('Expected a JSON-RPC result array');
    AResult^ := StringToUtf8(AResultJson.ToJSON);
    Result := True;
  finally
    AResponseJson.Free;
  end;
end;

end.

