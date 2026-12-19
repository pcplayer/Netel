unit P2P.Desktop.Codec.Intf;

interface

uses
  System.SysUtils;

type
  IDesktopJpegEncoder = interface
    ['{E5E4460D-CA55-4467-B053-E4B524E76ABB}']
    function Encode(const APixels: TBytes; AWidth, AHeight: Integer): TBytes;
  end;

  IDesktopJpegDecoder = interface
    ['{3C0FB445-E634-4A54-839E-AF34B6019398}']
    function Decode(const ABytes: TBytes; AWidth, AHeight: Integer;
      out APixels: TBytes): Boolean;
  end;

implementation

end.
