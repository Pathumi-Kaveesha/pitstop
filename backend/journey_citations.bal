// Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.

// The source numbers in a draft's blocks are places in the order of the contents it was written from. When the contents are linked in
// another order (or some were added or taken out), they are turned into the places in the order of now before the draft is revised, so
// a kept citation still points at the content it came from.

# The blocks of a draft with every source number changed from its place in the old order to its place in the new one.
#
# + block - The stored block
# + writtenOrder - The ids of the contents the draft was written from, in the order its blocks number them
# + linkedNow - The ids of the contents linked now, in their order
# + return - The block with its source numbers in the new order; a number whose content is no longer linked is left out
isolated function renumberCitations(json block, string[] writtenOrder, int[] linkedNow) returns json {
    map<int> newPlace = {};
    foreach int i in 0 ..< linkedNow.length() {
        newPlace[linkedNow[i].toString()] = i + 1;
    }
    return renumberValue(block, writtenOrder, newPlace);
}

isolated function renumberValue(json value, string[] writtenOrder, map<int> newPlace) returns json {
    if value is json[] {
        json[] items = [];
        foreach json item in value {
            items.push(renumberValue(item, writtenOrder, newPlace));
        }
        return items;
    }
    if value is map<json> {
        map<json> result = {};
        foreach [string, json] [key, item] in value.entries() {
            if key == "sources" {
                // A list of source numbers.
                result[key] = renumberList(item, writtenOrder, newPlace);
            } else if key.endsWith("Sources") {
                // One list of source numbers for each part (paragraphSources, bulletSources, rowSources).
                if item is json[] {
                    json[] rows = [];
                    foreach json row in item {
                        rows.push(renumberList(row, writtenOrder, newPlace));
                    }
                    result[key] = rows;
                } else {
                    result[key] = item;
                }
            } else {
                result[key] = renumberValue(item, writtenOrder, newPlace);
            }
        }
        return result;
    }
    return value;
}

isolated function renumberList(json list, string[] writtenOrder, map<int> newPlace) returns json {
    if list !is json[] {
        return list;
    }
    map<boolean> seen = {};
    int[] places = [];
    foreach json number in list {
        if number is int && number >= 1 && number <= writtenOrder.length() {
            int? place = newPlace[writtenOrder[number - 1]];
            if place is int && !seen.hasKey(place.toString()) {
                seen[place.toString()] = true;
                places.push(place);
            }
        }
    }
    int[] sorted = from int place in places
        order by place ascending
        select place;
    return sorted;
}
