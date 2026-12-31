unit MdNetelLocal.TestNodes;

interface

implementation

uses
  System.Generics.Collections, MdNetelLocal;

type
  TTestNodeSetup = class helper for TMdNetelLocal
    class procedure EnableTestNodes; static;
  end;

{作用：让同一验证进程模拟多个独立客户端。使用位置：多节点诊断工程初始化。
 实现方法：只为不同测试库提供独立槽位，同一路径仍共用一个模块和连接。
 写入时间：2026-12-30 20:16。}
class procedure TTestNodeSetup.EnableTestNodes;
begin
  TMdNetelLocal.FTestNodes := TDictionary<string, TMdNetelLocal>.Create;
end;

initialization
  TMdNetelLocal.EnableTestNodes;

end.
