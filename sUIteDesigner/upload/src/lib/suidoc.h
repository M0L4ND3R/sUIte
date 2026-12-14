// .suiDoc reader, policy checks and canonical writer for uploads.
//
// Format (little endian; docs/props_v6.md, presets/tools/suidoc.py, objects/modules/sUIteExport/SuiDoc.cpp):
//   "SUITEDOC" uint32 version uint32 objectCount
//   per object: uint64 id, uint32 type, uint32 stroke, uint32 fill, uint8 filled, uint8 visible, uint8 locked,
//     double strokeWidth, int32 layer, uint64 parentId, uint64 layerId, uint32 n, n x (double x, double y),
//     uint32 dataSize, data, uint8 closed, uint32 n, n x (uint32 pointType, double inX, inY, outX, outY),
//     [v5+] uint32 fillStyle, double x1, y1, x2, y2, uint32 stops, stops x (double offset, uint32 color, double opacity)
//     [v6+] uint32 lineCap
//   uint32 treeCount; per item: uint64 id, uint64 parent, uint32 kind, uint8 visible, uint8 locked,
//     uint32 len + UTF-16 name, uint32 len + UTF-16 componentType,
//     [v6+] uint32 propCount, propCount x (uint32 len + UTF-16 key, uint32 len + UTF-16 value)
//   [v7+] uint32 docPropCount, docPropCount x (key, value)   (optional in v7/v8 files; always written here)
//   v8 (sUIte 0.6): bytes as in v7; a Parent may have a Parent as its parent (groups, "pack.kind").
//
// The upload pipeline only ever publishes the output of WriteSuiDoc(model), never the uploaded bytes:
// anything the reader did not model (padding, hidden trailing data, odd encodings) can't survive.
#pragma once

#include "common.h"
#include "policy.h"

#include <utility>

namespace sui {

struct SdNode {
    uint32_t type = 0;
    double inX = 0, inY = 0, outX = 0, outY = 0;
};

struct SdStop {
    double offset = 0;
    uint32_t color = 0;
    double opacity = 0;
};

struct SdObject {
    uint64_t id = 0;
    uint32_t type = 0, stroke = 0, fill = 0;
    uint8_t filled = 0, visible = 0, locked = 0, closed = 0;
    double strokeWidth = 0;
    int32_t layer = 0;
    uint64_t parentId = 0, layerId = 0;
    std::vector<std::pair<double, double>> points;
    Bytes data;
    std::vector<SdNode> nodes;
    uint32_t fillStyle = 0;
    double fx1 = 0, fy1 = 0, fx2 = 0, fy2 = 0;
    std::vector<SdStop> stops;
    uint32_t lineCap = 0;
};

using SdProps = std::vector<std::pair<std::string, std::string>>;   // UTF-8

struct SdItem {
    uint64_t id = 0, parent = 0;
    uint32_t kind = 0;
    uint8_t visible = 0, locked = 0;
    std::string name, type;
    SdProps props;
};

struct SdDoc {
    uint32_t version = 0;
    std::vector<SdObject> objects;
    std::vector<SdItem> tree;
    SdProps docProps;
};

// Reads the bytes into doc; structural problems (truncation, impossible counts, bad UTF-16, trailing data,
// non-finite numbers) go to the report. Returns false when the document could not be read at all.
bool ReadSuiDoc(const Bytes& bytes, const Policy& policy, SdDoc& doc, Report& report);

// Checks a parsed document against the policy (allowlists, references, limits, custom code).
void CheckSuiDoc(const SdDoc& doc, const Policy& policy, Report& report);

// Canonical bytes of the model (same format version).
Bytes WriteSuiDoc(const SdDoc& doc);

}  // namespace sui
