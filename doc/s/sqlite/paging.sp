# Pager và transaction (pager.c, os.h)

use parsing from "parsing.sp"


type LockLevel = NoLock | SharedLock | ReservedLock | PendingLock | ExclusiveLock

type PagerState = Open | Reader | WriterLocked | WriterCachemod | WriterDbmod | WriterFinished | Errored

type PageImage = record
    bytes: list of int

type Pager = record
    state: PagerState
    lock: LockLevel
    db_size: int check value >= 0         # số trang hiện tại
    orig_size: int check value >= 0       # số trang lúc bắt đầu transaction
    cache: map of int to PageImage
    dirty: list of int                    # trang đã sửa trong cache
    journaled: list of int                # trang đã chép bản gốc vào journal
    synced: bool                          # journal đã xuống đĩa
    # Các luật an toàn (đầu file pager.c, mục "invariants")
    invariant state != WriterFinished or synced                   # (1) journal xuống đĩa trước
    invariant state != WriterDbmod or lock == ExclusiveLock       # (12)
    invariant state != WriterFinished or lock == ExclusiveLock
    invariant state == Open or state == Errored or lock != NoLock  # (13)
    invariant all p in dirty: p > orig_size or p in journaled     # (1a)(1c)

extern function os_lock(level: LockLevel) -> bool
    from c "libsqlite_os.so"

extern function os_unlock(level: LockLevel) -> bool
    from c "libsqlite_os.so"

extern function os_read_page(pgno: int) -> PageImage
    from c "libsqlite_os.so"
    reject IoError

extern function os_write_page(pgno: int, page: PageImage) -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function os_truncate(pages: int) -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function journal_append(pgno: int, page: PageImage) -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function journal_sync() -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function db_sync() -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function journal_delete() -> bool
    from c "libsqlite_os.so"
    reject IoError

# Có journal "nóng" (lần trước chết giữa chừng) thì phải phát lại trước khi đọc.
extern function journal_is_hot() -> bool
    from c "libsqlite_os.so"

action lock_to(pager: Pager, level: LockLevel)
    changes pager.lock
    reject Busy if not os_lock(level)
    set pager.lock = level

action unlock_to(pager: Pager, level: LockLevel)
    changes pager.lock
    try os_unlock(level)
    set pager.lock = level

# sqlite3PagerSharedLock: OPEN -> READER
action begin_read(pager: Pager)
    changes pager.state, pager.lock, pager.cache
    reject Misuse if pager.state != Open
    try lock_to(pager, SharedLock)
    if journal_is_hot()
        try lock_to(pager, ExclusiveLock)
        try playback(pager)
        try unlock_to(pager, SharedLock)
    set pager.state = Reader

# pager_unlock: READER hoặc ERROR -> OPEN
action end_read(pager: Pager)
    changes pager.state, pager.lock, pager.cache
    if pager.state == Reader or pager.state == Errored
        try unlock_to(pager, NoLock)
        set pager.cache = map of int to PageImage
        set pager.state = Open

# sqlite3PagerBegin: READER -> WRITER_LOCKED
action begin_write(pager: Pager, mode: LockMode)
    changes pager.state, pager.lock, pager.orig_size, pager.dirty, pager.journaled, pager.synced
    reject Misuse if pager.state != Reader
    if mode == ExclusiveMode
        try lock_to(pager, ExclusiveLock)
    else
        try lock_to(pager, ReservedLock)
    set pager.orig_size = pager.db_size
    set pager.dirty = list of int
    set pager.journaled = list of int
    set pager.synced = false
    set pager.state = WriterLocked

# sqlite3PagerWrite: chép bản gốc vào journal RỒI MỚI được sửa.
action write_page(pager: Pager, pgno: int, page: PageImage)
    changes pager.state, pager.cache, pager.dirty, pager.journaled, pager.synced, pager.db_size
    reject Misuse if pager.state != WriterLocked and pager.state != WriterCachemod and pager.state != WriterDbmod
    if pgno <= pager.orig_size and not (pgno in pager.journaled)
        let original = try os_read_page(pgno)
        try journal_append(pgno, original)
        add pgno to pager.journaled
        set pager.synced = false
    add page to pager.cache at pgno
    if not (pgno in pager.dirty)
        add pgno to pager.dirty
    if pgno > pager.db_size
        set pager.db_size = pgno
    if pager.state == WriterLocked
        set pager.state = WriterCachemod

# syncJournal: CACHEMOD -> DBMOD. Khoá PENDING do hệ điều hành tự lấy trên đường lên EXCLUSIVE.
action sync_journal(pager: Pager)
    changes pager.state, pager.lock, pager.synced
    reject Misuse if pager.state != WriterCachemod
    try lock_to(pager, ExclusiveLock)
    try journal_sync()
    set pager.synced = true
    set pager.state = WriterDbmod

# sqlite3PagerCommitPhaseOne: ghi trang bẩn xuống file rồi sync.
action commit_one(pager: Pager)
    changes pager.state, pager.lock, pager.synced
    reject Misuse if pager.state != WriterCachemod and pager.state != WriterDbmod
    if pager.state == WriterCachemod
        try sync_journal(pager)
    else if not pager.synced
        try journal_sync()
        set pager.synced = true
    try os_write_page(p, pager.cache[p]) for p in pager.dirty
    try db_sync()                          # (5) xong hết rồi mới được xoá journal
    set pager.state = WriterFinished
    ensure pager.synced else JournalNotSynced

# sqlite3PagerCommitPhaseTwo: xoá journal. Đây là điểm commit.
action commit_two(pager: Pager)
    changes pager.state, pager.lock, pager.dirty, pager.journaled
    reject Misuse if pager.state != WriterFinished and pager.state != WriterLocked
    if pager.state == WriterFinished
        try journal_delete()
    try end_write(pager)

action end_write(pager: Pager)
    changes pager.state, pager.lock, pager.dirty, pager.journaled
    set pager.dirty = list of int
    set pager.journaled = list of int
    try unlock_to(pager, SharedLock)
    set pager.state = Reader

action commit_pages(pager: Pager)
    changes pager
    if pager.state == WriterCachemod or pager.state == WriterDbmod
        try commit_one(pager)
    if pager.state == WriterFinished or pager.state == WriterLocked
        try commit_two(pager)
    try end_read(pager)

# pager_playback: chép bản gốc từ journal về file, cắt file về cỡ cũ (8).
action playback(pager: Pager)
    changes pager.cache
    ai do "đọc lần lượt các bản ghi journal, kiểm checksum, ghi bản gốc về đúng trang, cắt file về cỡ lúc bắt đầu, sync, xoá cache, xong hết mới xoá journal; như pager_playback" using pager changes pager.cache

action rollback_write(pager: Pager)
    changes pager.state, pager.lock, pager.dirty, pager.journaled, pager.cache, pager.db_size
    reject Misuse if pager.state == Open or pager.state == Reader or pager.state == Errored
    let broken = false
    if pager.state == WriterDbmod or pager.state == WriterFinished
        try playback(pager)                # file đã bị sửa, phải chép lại
        else
            set broken = true
    else if pager.state == WriterCachemod
        try journal_delete()               # file chưa bị sửa, chỉ bỏ journal
    if broken
        set pager.state = Errored          # không hoàn tác được: khoá pager lại
    else
        set pager.cache = map of int to PageImage
        set pager.db_size = pager.orig_size
        try end_write(pager)
