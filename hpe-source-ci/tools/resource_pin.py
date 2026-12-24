"""Fixed metadata for the exact user's previously approved resource release.
Central-directory SHA observed in successful metadata step of Actions run
51536626326 (2026-12-24); this is not a whole-archive digest.
"""
URL="https://github.com/MEDA898/voxel-resources-check/releases/download/resources/resources.zip"
SIZE=415511444
COUNT=29520
CD_SIZE=4014772
CD_SHA="967077bd6c9654c7cecf31f3910eed23b89050850899140e784d80bc319de699"
FILE_COUNT=23061
RANGE_COUNT=16
RANGE_BYTES=24756850
RAW_BYTES=159129287


# Verified single-record CRC/size/schema read in source-only Actions run
# 51539278001: raw 5778 bytes, exact SHA256 below. Exporter SHA also independently
# matches the actual 8717-byte source file:
# meehandaniel4/horizon-iOS@69462f01ee04c2d1040eb553fdbfc70217f71ff3
# mods/horizon/src/test/java/dev/horizonlab/parity/VanillaHeightmapOracle.java
# Git blob 6aab393dbba46a9052199fd4bbbd0a914d0a7a0d.
# These pins identify the user's existing compatible old exporter metadata,
# NOT the modern SDK version5 export or a promise of gameplay compatibility.
MANIFEST_SIZE=5778
MANIFEST_SHA="368ae30ea139edb5018a38a878ef9e939db0a4a5ceca1c5a9d8621d6bc847dfd"
EXPORTER_SHA="145c943637ed177cc4ef8a85f2484da8afd164868e84a8463882feec1653a860"
