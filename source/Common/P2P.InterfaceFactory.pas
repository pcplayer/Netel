unit P2P.InterfaceFactory;

interface

uses
  System.Classes, System.SysUtils;

type
  TInterfaceFactory<T: TInterfacedObject, constructor> = class
  private
    FItems: TInterfaceList;
    FMaxRetained: Integer;
    FReset: TProc<T>;
  public
    constructor Create(const AReset: TProc<T> = nil; AMaxRetained: Integer = 512);
    destructor Destroy; override;
    function GetInstance: IInterface;
  end;

implementation

{作用：建立一个指定实现类的接口实例池。
 使用位置：应用组装处为每种接口实现分别创建工厂。
 实现方法：保存重置回调、最大保留数和带锁的强接口列表。}
constructor TInterfaceFactory<T>.Create(const AReset: TProc<T>;
  AMaxRetained: Integer);
begin
  inherited Create;
  if AMaxRetained < 0 then
    raise EArgumentOutOfRangeException.Create('AMaxRetained must be nonnegative');
  FReset := AReset;
  FMaxRetained := AMaxRetained;
  FItems := TInterfaceList.Create;
end;

{作用：释放工厂持有的引用。
 使用位置：应用停止且不再借出实例时。
 实现方法：释放列表；仍由应用持有的接口继续存活到最后一个引用释放。}
destructor TInterfaceFactory<T>.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

{作用：借出指定实现类的接口实例。
 使用位置：应用层需要临时接口对象时。
 实现方法：在列表锁内查找仅由工厂持有的对象，重置后再交给调用者；
   若没有空闲对象则创建，且只在容量范围内保留工厂引用。}
function TInterfaceFactory<T>.GetInstance: IInterface;
var
  AIndex: Integer;
  AItem: IInterface;
  AInstance: T;
begin
  Result := nil;
  FItems.Lock;
  try
    for AIndex := 0 to FItems.Count - 1 do
    begin
      AItem := IInterface(FItems[AIndex]);
      if (AItem as TInterfacedObject).RefCount = 2 then
      begin
        AInstance := T(AItem as TInterfacedObject);
        if Assigned(FReset) then
          FReset(AInstance);
        Result := AItem;
        Exit;
      end;
      AItem := nil;
    end;

    AInstance := T.Create;
    AItem := AInstance;
    if Assigned(FReset) then
      FReset(AInstance);
    if FItems.Count < FMaxRetained then
      FItems.Add(AItem);
    Result := AItem;
  finally
    FItems.Unlock;
  end;
end;

end.
