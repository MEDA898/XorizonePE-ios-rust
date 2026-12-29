use std::{io::{Write,Cursor},fs};
use crate::zip::Zip;
fn write_archive(filename_count: usize, note:&[u8]) -> Vec<u8> {
    let mut w=zip::ZipWriter::new(Cursor::new(Vec::new()));
    let opt=zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored);
    w.start_file("pack.mcmeta",opt).unwrap(); w.write_all(br#"{"pack":{"description":"fixture","pack_format":97}}"#).unwrap();
    for i in 0..filename_count {w.start_file(format!("assets/test/{i}.bin"),opt).unwrap();w.write_all(b"a").unwrap();}
    w.set_raw_comment(note.to_vec().into_boxed_slice()).unwrap();
    w.finish().unwrap().into_inner()
}
fn both(bytes:Vec<u8>) {
    let parsed=zip::ZipArchive::new(Cursor::new(bytes.clone())).unwrap();
    assert!(parsed.index_for_name("pack.mcmeta").is_some(),"strict reference parser");
    let z=Zip::from_bytes(bytes.clone()).expect("B97 from_bytes");
    assert!(z.contains("pack.mcmeta")); assert!(z.read("pack.mcmeta").unwrap().starts_with(b"{"));
    let p=std::env::temp_dir().join(format!("std-zip-{}-{}.zip",std::process::id(),bytes.len()));
    fs::write(&p,&bytes).unwrap(); let z=Zip::open(&p);fs::remove_file(p).unwrap();
    let z=z.expect("B97 open"); assert!(z.contains("pack.mcmeta"));assert_eq!(z.names().count(),parsed.len());
}
#[test] fn zip64_standard_directory_more_than_65535_entries(){both(write_archive(65_536,b"archive comment"))}
#[test] fn zip_standard_maximum_comment(){both(write_archive(3,&vec![b'x';65535]))}
#[test] fn zip_standard_binary_comment_includes_footer_signature(){
 let mut note=b"valid archive comment containing bytes: ".to_vec();
 note.extend_from_slice(b"PK\x05\x06");
 note.extend_from_slice(&[0xAA;16]);note.extend_from_slice(&[0,0]);note.extend_from_slice(b"end.");
 both(write_archive(3,&note))
}
#[test]
fn standard_streamed_zip64_unicode_entries() {
    // Genuine streaming writer (data descriptors), force ZIP64 entry metadata,
    // a Unicode resource name and a long ordinary ZIP comment.
    let mut w=zip::ZipWriter::new_stream(Vec::new());
    let opt=zip::write::SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Deflated).large_file(true);
    w.start_file("pack.mcmeta",opt).unwrap();
    w.write_all(br#"{"pack":{"description":"streamed","pack_format":97}}"#).unwrap();
    w.start_file("assets/test/япон語.txt",opt).unwrap();
    w.write_all(b"normal resource").unwrap();
    w.set_raw_comment(vec![b'c'; 60000].into_boxed_slice()).unwrap();
    both(w.finish().unwrap().into_inner())
}
#[test]
fn standard_relative_offsets_with_leading_preamble() {
    // A non-executable plain prefix, as supported by ZIP readers for embedded
    // normal archives. Test the strict library first, then Horizon's wrapper.
    let body=write_archive(4,b"ordinary archive");
    let mut prefixed=b"Plain enclosing-format prefix\r\n".repeat(12);
    prefixed.extend(body);
    both(prefixed)
}
