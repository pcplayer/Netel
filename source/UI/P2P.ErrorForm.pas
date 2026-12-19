unit P2P.ErrorForm;

interface

uses
  System.Classes, Vcl.ActnList, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  System.Actions, Vcl.Controls;

type
  TErrorForm = class(TForm)
    ButtonActions: TActionList;
    CloseAction: TAction;
    ErrorMemo: TMemo;
    ButtonPanel: TPanel;
    CloseButton: TButton;
    procedure CloseWindow(ASender: TObject);
  public
    procedure ShowError(const AText: string);
  end;

implementation

uses
  Winapi.Messages;

{$R *.dfm}

{作用：显示完整异常正文。使用位置：主窗口的异常回调。
 实现方法：首次打开显示新异常，窗口可见时追加正文并恢复选择和滚动位置。
 写入时间：2026-12-01 00:05。}
procedure TErrorForm.ShowError(const AText: string);
var
  AFirstLine, ASelectionStart, ASelectionLength: Integer;
begin
  if not Visible then
  begin
    ErrorMemo.Lines.Text := AText;
    ErrorMemo.SelStart := 0;
    Show;
    Exit;
  end;

  AFirstLine := ErrorMemo.Perform(EM_GETFIRSTVISIBLELINE, 0, 0);
  ASelectionStart := ErrorMemo.SelStart;
  ASelectionLength := ErrorMemo.SelLength;
  ErrorMemo.Lines.Text := ErrorMemo.Lines.Text + sLineBreak + sLineBreak + AText;
  ErrorMemo.SelStart := ASelectionStart;
  ErrorMemo.SelLength := ASelectionLength;
  ErrorMemo.Perform(EM_LINESCROLL, 0,
    AFirstLine - ErrorMemo.Perform(EM_GETFIRSTVISIBLELINE, 0, 0));
end;

{作用：关闭异常窗口。使用位置：窗口底部的关闭按钮。
 实现方法：调用 VCL Close，保留由主窗体持有的窗口实例。
 写入时间：2026-12-01 00:05。}
procedure TErrorForm.CloseWindow(ASender: TObject);
begin
  Close;
end;

end.
