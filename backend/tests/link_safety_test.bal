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

import ballerina/test;

// The link check must refuse every address that leads to this machine or to a network only it can reach. None of the cases below needs a
// DNS answer: they are refused by their shape, or are address numbers that the machine reads without a lookup.

function refusedLinks() returns map<[string]> => {
    "loopback": ["https://127.0.0.1"],
    "loopback, short form": ["https://127.1"],
    "loopback as one number": ["https://2130706433"],
    "loopback in hex": ["https://0x7f.1"],
    "loopback in hex as one number": ["https://0x7f000001/x"],
    "loopback with a leading zero": ["https://0177.0.0.1"],
    "cloud metadata address": ["https://169.254.169.254/latest/meta-data"],
    "private ten": ["http://10.0.0.1"],
    "private 172.16": ["https://172.16.0.1"],
    "private 192.168": ["https://192.168.1.1/admin"],
    "five numbers": ["https://1.2.3.4.5"],
    "ipv6 loopback": ["https://[::1]"],
    "ipv6 mapped loopback": ["https://[::ffff:127.0.0.1]"],
    "ipv6 link-local": ["https://[fe80::1]"],
    "ipv6 unique-local": ["https://[fd00::1]"],
    "ipv6 nat64 of loopback": ["https://[64:ff9b::7f00:1]"],
    "ipv6 documentation": ["https://[2001:db8::1]"],
    "ipv6 second documentation range": ["https://[3fff::1]"],
    "localhost": ["https://localhost"],
    "localhost with a port": ["https://localhost:8443/x"],
    "internal name": ["https://foo.internal"],
    "intranet name": ["https://wiki.intranet/page"],
    "name with no dot": ["https://intranet"],
    "name with a trailing dot": ["https://a.b."],
    "name whose last part is a number": ["https://example.123"],
    "name whose last part is a hex number": ["https://cafe.0xde"],
    "user name and password": ["https://user:pass@example.com"],
    "trailing new line": ["https://example.com/\n"],
    "new line in the query": ["https://example.com/?a=1\nb=2"],
    "not http": ["ftp://example.com"],
    "script": ["javascript:alert(1)"],
    "no host": ["https://"],
    "empty": [""]
};

@test:Config {dataProvider: refusedLinks}
function linkThatMustNotBeVisited(string url) {
    test:assertFalse(isSafeToVisit(url), msg = string `${url} must not be visited`);
}

// An address number is judged without a lookup, so these are the same on every machine.
function visitedLinks() returns map<[string]> => {
    "public ipv4": ["https://8.8.8.8/dns"],
    "public ipv4 with a port and a query": ["http://1.1.1.1:8080?x=1"],
    "public ipv6": ["https://[2606:4700:4700::1111]/"],
    "public ipv6 with a path": ["https://[2a00:1450:4001:81b::200e]/search?q=1"]
};

@test:Config {dataProvider: visitedLinks}
function linkThatMayBeVisited(string url) {
    test:assertTrue(isSafeToVisit(url), msg = string `${url} may be visited`);
}

// A name needs a DNS answer. Where the machine has none (no network), the check is skipped rather than failing for the wrong reason.
@test:Config {}
function publicNameIsVisitedWhenItResolves() {
    if !resolvesOnlyToPublic("example.com") {
        return;
    }
    test:assertTrue(isSafeToVisit("https://example.com/docs?x=1"));
    // A name made only of the letters a to f is an ordinary name: it is looked up like any other, and not refused for its look.
    test:assertEquals(isSafeToVisit("https://cafe.de"), resolvesOnlyToPublic("cafe.de"));
}

function numberLikeHosts() returns map<[string, boolean]> => {
    "one number": ["2130706433", true],
    "hex": ["0x7f000001", true],
    "hex then number": ["0x7f.1", true],
    "octal": ["0177.0.0.1", true],
    "short": ["127.1", true],
    "five parts": ["1.2.3.4.5", true],
    "number at the end of a name": ["example.123", true],
    "hex number at the end of a name": ["cafe.0xde", true],
    "capital X": ["0X7F.0.0.1", true],
    "a name of the letters a to f": ["cafe.de", false],
    "another one": ["dead.be", false],
    "a name that starts with hex": ["0xcafe.de", false],
    "a name that starts with a number": ["123.example.com", false],
    "an ordinary name": ["example.com", false]
};

@test:Config {dataProvider: numberLikeHosts}
function hostWhoseLastPartIsANumber(string host, boolean expected) {
    test:assertEquals(LAST_LABEL_IS_NUMBER.isFullMatch(host), expected, msg = host);
}

function ipv4Cases() returns map<[string, boolean]> => {
    "google dns": ["8.8.8.8", true],
    "cloudflare": ["1.1.1.1", true],
    "just below the 172.16 block": ["172.15.255.255", true],
    "just above the 172.16 block": ["172.32.0.1", true],
    "just below shared": ["100.63.255.255", true],
    "just above shared": ["100.128.0.1", true],
    "this network": ["0.0.0.0", false],
    "private ten": ["10.1.2.3", false],
    "loopback": ["127.0.0.1", false],
    "loopback, any": ["127.255.255.254", false],
    "link-local, cloud metadata": ["169.254.169.254", false],
    "start of 172.16": ["172.16.0.1", false],
    "end of 172.16": ["172.31.255.255", false],
    "private 192.168": ["192.168.0.1", false],
    "start of shared": ["100.64.0.1", false],
    "end of shared": ["100.127.255.255", false],
    "documentation 192.0.2": ["192.0.2.1", false],
    "documentation 198.51.100": ["198.51.100.7", false],
    "documentation 203.0.113": ["203.0.113.9", false],
    "benchmark 198.18": ["198.18.0.1", false],
    "benchmark 198.19": ["198.19.255.255", false],
    "multicast": ["224.0.0.1", false],
    "reserved": ["240.0.0.1", false],
    "broadcast": ["255.255.255.255", false],
    "too few parts": ["1.2.3", false],
    "a part above 255": ["1.2.3.256", false],
    "not numbers": ["a.b.c.d", false]
};

@test:Config {dataProvider: ipv4Cases}
function ipv4IsPublic(string address, boolean expected) {
    test:assertEquals(isPublicIpv4(address), expected, msg = address);
}

// The machine writes an IPv6 address in full: eight groups of hex, no "::".
function ipv6Cases() returns map<[string, boolean]> => {
    "cloudflare": ["2606:4700:4700:0:0:0:0:1111", true],
    "google": ["2a00:1450:4001:81b:0:0:0:200e", true],
    "just outside the second documentation range": ["3fff:1000:0:0:0:0:0:1", true],
    "loopback": ["0:0:0:0:0:0:0:1", false],
    "unspecified": ["0:0:0:0:0:0:0:0", false],
    "ipv4 mapped, as it would be written": ["0:0:0:0:0:0:7f00:1", false],
    "link-local": ["fe80:0:0:0:0:0:0:1", false],
    "site-local": ["fec0:0:0:0:0:0:0:1", false],
    "unique-local": ["fd00:0:0:0:0:0:0:1", false],
    "unique-local, start": ["fc00:0:0:0:0:0:0:1", false],
    "multicast": ["ff02:0:0:0:0:0:0:1", false],
    "nat64": ["64:ff9b:0:0:0:0:7f00:1", false],
    "6to4": ["2002:c000:204:0:0:0:0:1", false],
    "teredo": ["2001:0:0:0:0:0:0:1", false],
    "documentation": ["2001:db8:0:0:0:0:0:1", false],
    "second documentation range": ["3fff:0:0:0:0:0:0:1", false],
    "end of the second documentation range": ["3fff:fff:ffff:ffff:ffff:ffff:ffff:ffff", false],
    "discard only": ["100:0:0:0:0:0:0:1", false],
    "too few groups": ["2606:4700:4700::1111", false],
    "not hex": ["zzzz:0:0:0:0:0:0:1", false]
};

@test:Config {dataProvider: ipv6Cases}
function ipv6IsPublic(string address, boolean expected) {
    test:assertEquals(isPublicIpv6(address), expected, msg = address);
}
