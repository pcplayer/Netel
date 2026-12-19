unit P2P.FileTransfers.Intf;

interface

type
  TFileTaskStatus = (ftsPending, ftsWaiting, ftsTransferring, ftsOffline,
    ftsComplete, ftsDeclined, ftsError, ftsResuming);

  TFileTaskSnapshot = record
    Id, PeerId, DisplayName, LocalPath, ErrorText: string;
    Outgoing, HasAverageRate: Boolean;
    SavedBytes, TotalBytes, BytesPerSecond, AverageBytesPerSecond: Int64;
    Status: TFileTaskStatus;
    StartedAt, FinishedAt: TDateTime;
    ElapsedMilliseconds: UInt64;
  end;

  TFileRemovalNotice = procedure(const AText: string) of object;

  IFileTransfers = interface
    ['{85F71D1F-1C7C-4CF8-956B-04D242B9D77E}']
    // 返回本轮是否有文件新块已交给 Session。
    function Pump: Boolean;
    function Snapshot: TArray<TFileTaskSnapshot>;
    procedure SendFile(const APeerId, APath: string);
    procedure Accept(const AId, APath: string; AAllowOverwrite: Boolean = False);
    procedure Decline(const AId: string);
    procedure DeleteTask(const AId: string);
    procedure ClearFinishedTasks;
    procedure SetRemovalNotice(AHandler: TFileRemovalNotice);
  end;

const
  FILE_TASK_FINISHED = [ftsComplete, ftsDeclined, ftsError];

implementation

end.
