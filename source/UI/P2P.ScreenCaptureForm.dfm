object ScreenCaptureForm: TScreenCaptureForm
  BorderStyle = bsNone
  ClientHeight = 300
  ClientWidth = 400
  FormStyle = fsStayOnTop
  KeyPreview = True
  Position = poDesigned
  Scaled = False
  Cursor = crCross
  OnKeyDown = CaptureKeyDown
  OnMouseDown = CaptureMouseDown
  OnMouseMove = CaptureMouseMove
  OnMouseUp = CaptureMouseUp
  OnPaint = PaintCapture
  OnShow = ShowCapture
end
