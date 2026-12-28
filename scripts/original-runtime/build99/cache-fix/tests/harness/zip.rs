//! Read-only ZIP archives (resource packs, data packs and the unifont glyph
//! archive), on the `zip` crate. Like Java's `ZipFile` (what vanilla's
//! `FilePackResources` reads with), the file stays open and only what is asked
//! for is read, and entries aren't CRC-checked.
use std::{
    collections::BTreeMap,
    fs,
    io::{self, Read, Seek, SeekFrom},
    path::Path,
    sync::Arc,
};
use zip::{CompressionMethod, ZipArchive};

/// The most one entry inflates to: far above any real pack file, but a zip
/// bomb stops here.
const MAX_ENTRY: usize = 1 << 30;

/// One archive with its entries indexed by name (`\` read as `/`), files
/// and folders apart.
pub struct Zip {
    archive: ZipArchive<Reader>,
    entries: BTreeMap<String, usize>,
    /// Folder entries (`name/`) by their name without the slash.
    folders: BTreeMap<String, usize>,
    /// The archive's length: no size an entry claims can be bigger.
    len: usize,
}
fn invalid(e: impl std::fmt::Display) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, e.to_string())
}
/// `file`'s bytes at `at`, which any number of readers may do at once: the
/// file has no cursor for them to share.
fn read_at(file: &fs::File, out: &mut [u8], at: u64) -> io::Result<usize> {
    #[cfg(unix)]
    return std::os::unix::fs::FileExt::read_at(file, out, at);
    #[cfg(windows)]
    return std::os::windows::fs::FileExt::seek_read(file, out, at);
}
/// The bytes of `file` from `start` to `end`.
fn read_range(file: &fs::File, start: u64, end: u64) -> io::Result<Vec<u8>> {
    let mut out = vec![0; (end - start) as usize];
    let mut done = 0;
    while done < out.len() {
        match read_at(file, &mut out[done..], start + done as u64)? {
            0 => return Err(io::ErrorKind::UnexpectedEof.into()),
            read => done += read,
        }
    }
    Ok(out)
}
/// The archive as the `zip` crate sees it: the file's bytes, with its tail
/// (the central directory on, END record normalized) from memory. A clone
/// shares both and has its own position.
#[derive(Clone)]
struct Reader {
    /// What comes before the tail; none when the tail is the whole archive.
    file: Option<Arc<fs::File>>,
    tail: Arc<[u8]>,
    tail_at: u64,
    position: u64,
}
impl Read for Reader {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        let read = match self.position.checked_sub(self.tail_at) {
            Some(into) => {
                let rest = self.tail.get(into as usize..).unwrap_or_default();
                let read = rest.len().min(out.len());
                out[..read].copy_from_slice(&rest[..read]);
                read
            }
            None => {
                let before = (self.tail_at - self.position).min(out.len() as u64) as usize;
                match &self.file {
                    Some(file) => read_at(file, &mut out[..before], self.position)?,
                    None => 0,
                }
            }
        };
        self.position += read as u64;
        Ok(read)
    }
}
impl Seek for Reader {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let position = match to {
            SeekFrom::Start(at) => Some(at),
            SeekFrom::End(by) => (self.tail_at + self.tail.len() as u64).checked_add_signed(by),
            SeekFrom::Current(by) => self.position.checked_add_signed(by),
        };
        self.position = position.ok_or_else(|| invalid("seek before the archive's start"))?;
        Ok(self.position)
    }
}
impl Zip {
    /// Reads the central directory, not the entries: opening a pack of many
    /// gigabytes for its `pack.mcmeta` costs what opening a small one does.
    pub fn open(path: &Path) -> io::Result<Self> {
        let file = fs::File::open(path)?;
        let len = file.metadata()?.len();
        let mut tail_at = len.saturating_sub((END_HEADER + u16::MAX as usize) as u64);
        let mut tail = read_range(&file, tail_at, len)?;
        if let Some(end) = find_end(&tail) {
            let directory = u32_at(&tail, end + 12);
            let start = (tail_at + end as u64).saturating_sub(directory.into());
            // All ones says the real length is in the Zip64 record instead.
            if directory != u32::MAX && start < tail_at {
                tail_at = start;
                tail = read_range(&file, tail_at, len)?;
            }
        }
        normalize_end(&mut tail);
        Self::new(Reader {
            file: Some(Arc::new(file)),
            tail: Arc::from(tail),
            tail_at,
            position: 0,
        })
    }
    pub fn from_bytes(mut data: Vec<u8>) -> io::Result<Self> {
        normalize_end(&mut data);
        Self::new(Reader {
            file: None,
            tail: Arc::from(data),
            tail_at: 0,
            position: 0,
        })
    }
    fn new(reader: Reader) -> io::Result<Self> {
        let len = (reader.tail_at + reader.tail.len() as u64) as usize;
        let archive = ZipArchive::new(reader).map_err(invalid)?;
        let (mut entries, mut folders) = (BTreeMap::new(), BTreeMap::new());
        for i in 0..archive.len() {
            let Some(name) = archive.name_for_index(i) else {
                continue;
            };
            let name = name.map_err(invalid)?.replace('\\', "/");
            match name.strip_suffix('/') {
                Some(folder) => folders.insert(folder.to_owned(), i),
                None => entries.insert(name, i),
            };
        }
        Ok(Self {
            archive,
            entries,
            folders,
            len,
        })
    }
    /// The central directory on, as read at opening: every entry's name, sizes
    /// and checksum, so what changes with the archive's content.
    pub fn directory(&self) -> Arc<[u8]> {
        self.archive.clone().into_inner().tail
    }
    /// The files, as `FilePackResources.listResources` lists them (folder
    /// entries skipped).
    pub fn names(&self) -> impl Iterator<Item = &str> {
        self.entries.keys().map(String::as_str)
    }
    /// `FilePackResources.getResource` through `ZipFile.getEntry`: the file
    /// `name`, else the folder entry `name/`, whose bytes Java reads like a
    /// file's (Loka's pack stores its `pack.mcmeta` and `pack.png` that way).
    fn index(&self, name: &str) -> Option<usize> {
        self.entries
            .get(name)
            .or_else(|| self.folders.get(name))
            .copied()
    }
    pub fn contains(&self, name: &str) -> bool {
        self.index(name).is_some()
    }
    pub fn read(&self, name: &str) -> io::Result<Vec<u8>> {
        let index = self
            .index(name)
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, name.to_owned()))?;
        // A clone shares the reader's data and the central directory: reading
        // needs `&mut`.
        let mut archive = self.archive.clone();
        let mut entry = archive.by_index_raw(index).map_err(invalid)?;
        let method = entry.compression();
        let mut raw = Vec::with_capacity((entry.compressed_size() as usize).min(self.len));
        entry.read_to_end(&mut raw)?;
        match method {
            CompressionMethod::Stored => Ok(raw),
            CompressionMethod::Deflated => {
                // Java's ZipFile trusts neither size an entry declares: it
                // inflates the stream to its end and keeps what comes out.
                // Packs in the wild (a Nexo-generated one served through
                // Dropbox, for one) carry central-directory sizes that point
                // at other files, and miniz_oxide, which refuses input past
                // the stream's end, failed whole entries with "corrupt
                // deflate stream" and with them the whole pack. Only the
                // size limit stands between the archive and a zip bomb.
                let decoder = flate2::read::DeflateDecoder::new(raw.as_slice());
                let mut decoded = Vec::with_capacity(raw.len().min(MAX_ENTRY));
                decoder
                    .take(MAX_ENTRY as u64 + 1)
                    .read_to_end(&mut decoded)
                    .map_err(|_| invalid("corrupt deflate stream"))?;
                if decoded.len() > MAX_ENTRY {
                    return Err(invalid("entry inflates past the size limit"));
                }
                Ok(decoded)
            }
            _ => Err(invalid("unsupported zip compression")),
        }
    }
}

/// The 22 fixed bytes of the end-of-central-directory record.
const END_HEADER: usize = 22;

fn u16_at(data: &[u8], at: usize) -> u16 {
    u16::from_le_bytes(data[at..at + 2].try_into().unwrap())
}
fn u32_at(data: &[u8], at: usize) -> u32 {
    u32::from_le_bytes(data[at..at + 4].try_into().unwrap())
}

/// Where the END record starts. Its comment can hide the signature: scan back
/// through the last 64 KiB, like every zip reader.
fn find_end(data: &[u8]) -> Option<usize> {
    if data.len() < END_HEADER {
        return None;
    }
    let start = data.len().saturating_sub(END_HEADER + u16::MAX as usize);
    (start..=data.len() - END_HEADER).rev().find(|&pos| {
        data[pos..pos + 4] == [0x50, 0x4b, 0x05, 0x06]
            && pos + END_HEADER + u16_at(data, pos + 20) as usize <= data.len()
    })
}

/// Java's `ZipFile` ignores the END record's disk numbers and file counts,
/// reading the central directory from `cenpos` to `cenpos + cenlen` whatever
/// they say; the `zip` crate insists the record agrees with the directory.
/// Packs written while streaming (Nexo serves them for gommehd.net, for one)
/// leave every file's local header a stub and the END counts and disk number
/// at 0 and 0xFFFF: archives Java opens but the crate refuses. Count the real
/// directory entries and normalize the record so it does not look multi-disk
/// or empty.
fn normalize_end(data: &mut [u8]) {
    let Some(end) = find_end(data) else { return };
    // The directory's real position and length, as Java derives them; the
    // recorded offset is relative to the archive's start.
    let cenlen = u32_at(data, end + 12) as usize;
    let cenpos = end.saturating_sub(cenlen);
    let mut count = 0u16;
    let mut p = cenpos;
    while p + 46 <= end && data[p..p + 4] == [0x50, 0x4b, 0x01, 0x02] {
        count = count.saturating_add(1);
        p += 46
            + u16_at(data, p + 28) as usize
            + u16_at(data, p + 30) as usize
            + u16_at(data, p + 32) as usize;
    }
    let disk = u16_at(data, end + 4);
    let with_directory = u16_at(data, end + 6);
    if disk == with_directory && u16_at(data, end + 8) == count && u16_at(data, end + 10) == count {
        return;
    }
    data[end + 4..end + 10].fill(0);
    data[end + 8..end + 10].copy_from_slice(&count.to_le_bytes());
    data[end + 10..end + 12].copy_from_slice(&count.to_le_bytes());
}

