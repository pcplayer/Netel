unit P2P.BoardForm;

interface

uses
  System.Classes, Vcl.Controls, Vcl.Forms, P2P.BoardFrame;

type
  TBoardForm = class(TForm)
    BoardFrame: TBoardFrame;
  protected
    procedure DoHide; override;
    procedure KeyDown(var AKey: Word; AShift: TShiftState); override;
  end;

implementation

{$R *.dfm}

{作用：关闭窗口时结束未提交的手势。使用位置：VCL 主线程的画板界面。
 实现方法：关闭窗口时结束未提交的手势。写入时间：2026-12-01 14:05。}
procedure TBoardForm.DoHide;
begin
  BoardFrame.CancelGesture;
  inherited;
end;

{作用：将快捷键交给当前画板。使用位置：画板窗体启用键盘预览时。
 实现方法：先由 Frame 处理图片快捷键，其余按键交回 VCL。写入时间：2026-12-04 04:04。}
procedure TBoardForm.KeyDown(var AKey: Word; AShift: TShiftState);
begin
  BoardFrame.HandleBoardKey(AKey, AShift);
  if AKey <> 0 then
    inherited;
end;

end.

