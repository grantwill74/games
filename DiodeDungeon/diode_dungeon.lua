-- title:   Diode Dungeon
-- author:  Grant Williams
-- desc:    A Hamiltonian Path puzzle game, inspired by Pyramids of Ra
-- site:    grant-williams.info/Games
-- license: AGPL-3.0-or-later
-- version: 0.1
-- script:  lua

--- system constants

DEV = true
CheatsEnabled = DEV

SCRN_W_px = 240
SCRN_H_px = 136

TILE_W = 8
TILE_H = 8
SCRN_W_tl = SCRN_W_px // TILE_W
SCRN_H_tl = SCRN_H_px // TILE_H

--- default palatte
Pal = {
    Black = 0,
    Maroon = 1,
    Red = 2,
    Orange = 3,
    Yellow = 4,
    Lime = 5,
    Green = 6,
    Teal = 7,
    Navy = 8,
    Blue = 9,
    LtBlue = 10,
    Cyan = 11,
    White = 12,
    LtGray = 13,
    Gray = 14,
    DrkGray = 15
}

--- basic tile types. (stored in tile flags)
--- @enum TileType
TileType = {
    Empty = 0,
    Wall = 1,
    Start = 2,
    Exit = 3,
    DiodeOn = 4,
    Diode1 = 5,
    Diode2 = 6,
    Diode3 = 7,
    Floor = 8,
}


---@enum TilePass
TilePass = {
    Block = 0,  -- movement is impossible
    Walk = 1,   -- normal movement
    Light = 2,  -- normal movement but adds light level
    Die = 3,    -- movement causes death
}

---@class TileInfo
---@field pass TilePass
---@field becomes nil|TileType
TileInfo = {}

---@param pass TilePass
---@param becomes nil|TileType
---@return TileInfo
function TileInfo.new(pass, becomes)
    local self = setmetatable({}, {__index = TileInfo})
    self.pass = pass
    self.becomes = becomes
    return self
end

function TileInfo:enterable()
    return self.pass ~= TilePass.Block
end

---@alias TileMeta table<integer, TileInfo>
TileMeta = {
    [TileType.Empty]   = TileInfo.new(TilePass.Block),
    [TileType.Wall]    = TileInfo.new(TilePass.Block),
    [TileType.Start]   = TileInfo.new(TilePass.Walk),
    [TileType.Exit]    = TileInfo.new(TilePass.Walk),
    [TileType.DiodeOn] = TileInfo.new(TilePass.Die),
    [TileType.Diode1]  = TileInfo.new(TilePass.Light, TileType.DiodeOn),
    [TileType.Diode2]  = TileInfo.new(TilePass.Light, TileType.Diode1),
    [TileType.Diode3]  = TileInfo.new(TilePass.Light, TileType.Diode2),
    [TileType.Floor]   = TileInfo.new(TilePass.Walk),
}

---@param ttype TileType
---@return boolean
function Lightable(ttype)
    local meta = TileMeta[ttype]
    return meta.pass == TilePass.Light and ttype ~= TileType.DiodeOn
end

---@alias SpriteId integer

--- Static Data
Tic = 0 -- global tick counter (local counters stored in states that need them)

--- Basic functions

---@param text string
---@return number
function PrintW(text)
    return print(text, SCRN_W_px, 0) --[[@as integer]]
end

---@param w number
---@param off number|nil
---@return number
function CenterOff(w, off)
    return w // 2 + (off or 0)
end

--- assert an invariant
---@param cond boolean
---@param msg string
function Inv(cond, msg)
    if DEV and not cond then
        error('Invariant failed: ' .. msg, 2)
    end
end
--- Maybe: if there are any expensive invariants, make a version
--- of Inv that takes a function and only executes it in DEV mode.

---ToString function mainly for tables
---@param value any
---@return string
function ToS(value)
    if type(value) == "table" then
        local keys = {}
        local values = {}
        for k, v in pairs(value) do
            table.insert(keys, ToS(k))
            table.insert(values, ToS(v))
        end

        -- array table?
        if #keys == #value then
            return "[" .. table.concat(values, ",") .. "]"
        end

        local result = {}
        for i=1,#keys do
            table.insert(result, keys[i] .. "=" .. values[i])
        end
        return "{" .. table.concat(result, ",") .. "}"
    else
        return tostring(value)
    end
end

---performs a deep copy of the given value
---@param val any
---@return any
function Clone(val)
    if type(val) ~= 'table' then return val end
    local clone = {}
    for k, v in pairs(val) do
        clone[k] = Clone(v)
    end
    return clone
end

---Select a screen from the greater map area
---@param screenCol integer
---@param screenRow integer
function ScreenCoords(screenCol, screenRow)
    Inv(screenCol >= 0 and screenRow >= 0, "ScreenCoords: indices are non-negative")
    return screenCol * SCRN_W_tl, screenRow * SCRN_H_tl
end

--- Mouse state
MouseLeft = false
MouseRight = false
MouseLeftJustPressed = false
MouseRightJustPressed = false
MouseLeftJustReleased = false
MouseRightJustReleased = false
MouseX = 0
MouseY = 0

---@return nil
function TickMouse()
    local x, y, left, _, right = mouse()
    MouseLeftJustPressed = not MouseLeft and left
    MouseRightJustPressed = not MouseRight and right
    MouseLeftJustReleased = MouseLeft and not left
    MouseRightJustReleased = MouseRight and not right

    MouseLeft = left
    MouseRight = right
    MouseX, MouseY = x, y
end

PAL_MAP_ADDR = 0x3FF0

---@param index integer
---@param mappedTo integer
---@return nil
function PalMapPoke(index, mappedTo)
    poke4((PAL_MAP_ADDR << 1) + index, mappedTo)
end

---@param index integer
---@return integer
function PalMapPeek(index)
    return peek4((PAL_MAP_ADDR << 1) + index)
end


---@class Text
---@field text string
---@field w integer
Text = {}

---@param text string
---@return Text
function Text.new(text)
    local self = setmetatable({}, {__index = Text})
    self.text = text
    self.w = PrintW(text)
    return self
end


---@param nTicks integer
---@return string
function FormatTimeDuration(nTicks)
    local ticks = nTicks % 60
    local secs = (nTicks // 60) % 60
    local mins = nTicks // 3600
    return string.format("%02d:%02d %02dt", mins, secs, ticks)
end


PageIds = {
    Tiles = 0,
    Sprites = 1,
    Map = 2,
    Sfx = 3,
    Music = 4,
    Palette = 5,
    Flags = 6
}

PageMasks = {
    Tiles = 1 << PageIds.Tiles,
    Sprites = 1 << PageIds.Sprites,
    Map = 1 << PageIds.Map,
    Sfx = 1 << PageIds.Sfx,
    Music = 1 << PageIds.Music,
    Palette = 1 << PageIds.Palette,
    Flags = 1 << PageIds.Flags,
}

--- Manages the page-state for the machine. 
--- don't call sync anymore. instead, let Pager manage it.
--- Tic-80 only permits sync to be called once per frame. calls beyond the first
--- are ignored. This led to some brutal audio bugs in the past.
--- 
--- Pump contract: while the queue is non-empty, the current state is not ticked.
--- Therefore: states may enqueue in enter() and trust that memory is correct
--- when ticked.
--- 
--- This class will queue the sync and execute it the next time it is ticked.
--- @class Pager
--- @field pageStates [integer, integer, integer, integer, integer, integer, integer]
--- @field lastSync integer
Pager = {
    pageStates = {0, 0, 0, 0, 0, 0, 0},
    lastSync = -1,
    queue = {}
}

MAX_PAGER_QUEUE_SIZE = 16

--- enqueue a page change to be executed when sync is available
---@param mask integer
---@param page integer
---@param tocart boolean
function Pager.sync(mask, page, tocart)
    Inv(#Pager.queue <= MAX_PAGER_QUEUE_SIZE, "pager: queue size exceeded")

    table.insert(Pager.queue, {mask = mask, page = page, tocart = tocart})
end


--- @return boolean # whether a page change was processed
function Pager.tick()
    if #Pager.queue == 0 then return false end
    if Pager.lastSync >= Tic then return false end

    local nextSync = table.remove(Pager.queue, 1)
    local mask = nextSync.mask
    local page = nextSync.page
    local needChange = nextSync.tocart -- always sync if it's to the cart

    for i=0, 6 do
        if mask & (1 << i) ~= 0 then
            needChange = needChange or Pager.pageStates[i + 1] ~= page
            Pager.pageStates[i + 1] = page
        end
    end
    Pager.lastSync = Tic

    if needChange then
        sync(mask, page, nextSync.tocart)
    end

    return needChange
end

---@return boolean
function Pager.busy()
    return #Pager.queue > 0
end

---@class Room
---@field name string
---@field w integer
---@field h integer
---@field tlx integer   # top left col of the room in the map
---@field tly integer   # top left row of the room in the map
---@field cells TileType[][]
---@field touchesLeft integer
---@field nDiodes integer
---@field maxTouches integer # the largest number of diode touches that could be made on the room
---@field startCol integer
---@field startRow integer
---@field exitCol integer
---@field exitRow integer
Room = {}

ROOM_MAX_WIDTH = SCRN_W_tl
ROOM_MAX_HEIGHT = SCRN_H_tl - 1

--- Eventually we will select from a group of wall tiles based on their
--- neighbors for consistency. However, for now, a simple direct mapping.
--- @type table<TileType, SpriteId>
TileGraphics = {
    [TileType.Empty]    = 0,
    [TileType.Wall]     = 169,   -- base tile: wall resolver will choose a variant
    [TileType.Floor]    = 161,
    [TileType.Start]    = 160,
    [TileType.Exit]     = 128,   -- base, non-flashed state
    [TileType.Diode1]   = 82,
    [TileType.Diode2]   = 83,
    [TileType.Diode3]   = 84,
    [TileType.DiodeOn]  = 81,
}

TileGraphicsExtra = {
    ExitFlash = 129,
}

NeighBits = {
    North   = 1 << 0,
    East    = 1 << 1,
    South   = 1 << 2,
    West    = 1 << 3,
}

WallGraphics = {
    [0]              = 142,
    [NeighBits.North] = 172,
    [NeighBits.East]  = 155,
    [NeighBits.South] = 140,
    [NeighBits.West]  = 157,
    [NeighBits.North | NeighBits.East | NeighBits.South | NeighBits.West] = 156,
    [NeighBits.North | NeighBits.East]    = 219,
    [NeighBits.North | NeighBits.South]   = 203,
    [NeighBits.North | NeighBits.West]    = 221,
    [NeighBits.East | NeighBits.South]    = 187,
    [NeighBits.East | NeighBits.West]     = 188,
    [NeighBits.South | NeighBits.West]    = 189,
    [NeighBits.North | NeighBits.East | NeighBits.South]   = 159,
    [NeighBits.North | NeighBits.East | NeighBits.West]    = 191,
    [NeighBits.North | NeighBits.South | NeighBits.West]   = 175,
    [NeighBits.East | NeighBits.South | NeighBits.West]    = 143,
}

---create an empty room with the given width and height
---@param name string
---@param w integer
---@param h integer
---@return Room
function Room.new(name, w, h)
    Inv(w <= ROOM_MAX_WIDTH, "room: width exceeds maximum")
    Inv(h <= ROOM_MAX_HEIGHT, "room: height exceeds maximum")
    Inv(w > 0, "room: width must be positive")
    Inv(h > 0, "room: height must be positive")

    local self = setmetatable({}, {__index = Room})
    self.w = w
    self.h = h
    self.tlx = 0
    self.tly = 0
    self.startCol = 0
    self.startRow = 0
    self.exitCol = -1
    self.exitRow = -1
    self.name = name
    self.cells = {}
    self.touchesLeft = 0
    self.maxTouches = 0
    self.nDiodes = 0
    for row=1,h do
        self.cells[row] = {}
        for col=1,w do
            self.cells[row][col] = 0
        end
    end
    return self
end

---load a room from the map from the given coordinates and dimensions.
---Uses tile flags to determine the identity of tiles
---@param name string
---@param x integer # zero based
---@param y integer # zero based
---@param w integer
---@param h integer
function Room.fromMap(name, x, y, w, h)
    local room = Room.new(name, w, h)
    for row=1,h do
        for col=1,w do
            local sprId = mget(x + col - 1, y + row - 1)
            local tileType = 0
            tileType = tileType | (fget(sprId, 0) and 1 or 0)
            tileType = tileType | ((fget(sprId, 1) and 1 or 0) << 1)
            tileType = tileType | ((fget(sprId, 2) and 1 or 0) << 2)
            tileType = tileType | ((fget(sprId, 3) and 1 or 0) << 3)
            Inv(TileMeta[tileType] ~= nil, 'room: unknown tile type')
            Inv(tileType ~= 0 or sprId == 0,
                'room: only spr #0 is allowed to be empty. Got: ' .. ToS(sprId))
            room.cells[row][col] = tileType
            if tileType == TileType.Start then
                room.startCol = col
                room.startRow = row
            end
            if tileType == TileType.Exit then
                room.exitCol = col
                room.exitRow = row
            end
            room.touchesLeft = room.touchesLeft + TileNTouches(tileType)
            room.nDiodes = room.nDiodes + (TileIsDiode(tileType) and 1 or 0)
            room.maxTouches = math.max(room.maxTouches, room.touchesLeft)
        end
    end

    Inv(room.startCol > 0 and room.startRow > 0, 'room: no starting tile')
    Inv(room.exitCol > 0 and room.exitRow > 0, 'room: no exit tile')

    return room
end


function Room:render(tlx, tly)
    self.tlx = tlx
    self.tly = tly
    for row=1,self.h do
        for col=1,self.w do
            local tileType = self.cells[row][col]
            self:setCell(col, row, tileType)
        end
    end
end

function Room:makeTilesSafe()
    for row=1,self.h do
        for col=1,self.w do
            local tileType = self.cells[row][col]
            if tileType == TileType.DiodeOn then
                self:setCell(col, row, TileType.Floor)
            end
        end
    end

    self:render(self.tlx, self.tly)
end

---@return TileType
function Room:tileType(col, row)
    if row < 1 or row > self.h then return TileType.Empty end
    if col < 1 or col > self.w then return TileType.Empty end
    return self.cells[row][col]
end

---@param col integer
---@param row integer
---@return TileInfo
function Room:tileInfo(col, row)
    return TileMeta[self:tileType(col, row)]
end

NeighborOffsets = {
    {col = 0, row = -1, bits = NeighBits.North, oppBits = NeighBits.South},
    {col = 0, row = 1, bits = NeighBits.South, oppBits = NeighBits.North},
    {col = 1, row = 0, bits = NeighBits.East, oppBits = NeighBits.West},
    {col = -1, row = 0, bits = NeighBits.West, oppBits = NeighBits.East},
}

---@param col integer
---@param row integer
---@param ofType TileType
---@return integer
function Room:neighbors(col, row, ofType)
    local bits = 0
    for _, neigh in ipairs(NeighborOffsets) do
        if self:tileType(col + neigh.col, row + neigh.row) == ofType then
            bits = bits | neigh.bits
        end
    end

    return bits
end

function Room:roomCoordsToWorld(col, row)
    return col - 1 + self.tlx, row - 1 + self.tly
end

---@param tileType TileType
---@return integer
function TileNTouches(tileType)
    return tileType == TileType.Diode3 and 3 or
           tileType == TileType.Diode2 and 2 or
           tileType == TileType.Diode1 and 1 or 0
end

---@param tileType TileType
---@return boolean
function TileIsDiode(tileType)
    return tileType == TileType.Diode1 or
        tileType == TileType.Diode2 or
        tileType == TileType.Diode3
end

function Room:setCell(col, row, tileType)
    Inv(col >= 1 and col <= self.w, "room: column out of bounds")
    Inv(row >= 1 and row <= self.h, "room: row out of bounds")
    Inv(TileMeta[tileType] ~= nil, "room: unknown tile type")
    local formerType = self:tileType(col, row)
    local formerNTouches = TileNTouches(formerType)
    local formerIsDiode = TileIsDiode(formerType) and 1 or 0

    self.cells[row][col] = tileType
    local nowNTouches = TileNTouches(tileType)
    local nowIsDiode = TileIsDiode(tileType) and 1 or 0

    local dTouches = nowNTouches - formerNTouches
    local dDiode = nowIsDiode - formerIsDiode

    self.touchesLeft = self.touchesLeft + dTouches
    self.maxTouches = math.max(self.maxTouches, self.touchesLeft)
    self.nDiodes = self.nDiodes + dDiode

    Inv(self.touchesLeft >= 0, "cannot have fewer than 0 touches")

    ---@type integer|nil
    local spr = nil

    local worldX, worldY = self:roomCoordsToWorld(col, row)

    if tileType == TileType.Wall then
        local neigh = self:neighbors(col, row, TileType.Wall)
        for _, off in ipairs(NeighborOffsets) do
            local neighType = self:tileType(col + off.col, row + off.row)
            if neighType ~= TileType.Wall then goto continue end
            if (neigh & off.bits) ~= 0 then
                local neighborsBits = self:neighbors(col + off.col, row + off.row, TileType.Wall)
                neighborsBits = neighborsBits | off.oppBits
                local neighSpr = WallGraphics[neighborsBits]
                mset(worldX + off.col, worldY + off.row, neighSpr)
            end
            ::continue::
        end
        spr = WallGraphics[neigh]
    elseif formerType == TileType.Wall then
        local neigh = self:neighbors(col, row, TileType.Wall)
        for _, off in ipairs(NeighborOffsets) do
            local neighType = self:tileType(col + off.col, row + off.row)
            if neighType ~= TileType.Wall then goto continue end
            if (neigh & off.bits) ~= 0 then
                local neighborsBits = self:neighbors(col + off.col, row + off.row, TileType.Wall)
                -- neighborsBits = neighborsBits ~ off.oppBits
                -- commented out: the bits are already right from self:neighbors
                local neighSpr = WallGraphics[neighborsBits]
                local neighWorldX, neighWorldY = self:roomCoordsToWorld(col + off.col, row + off.row)
                mset(neighWorldX, neighWorldY, neighSpr)
            end
            ::continue::
        end
        spr = TileGraphics[tileType]
    else
        spr = TileGraphics[tileType]
    end

    Inv(spr ~= nil, 'room: unknown tile type')
    spr = spr --[[@as integer]]
    mset(worldX, worldY, spr)
end

function Room:touch(col, row)
    Inv(col >= 1 and col <= self.w, "room: column out of bounds")
    Inv(row >= 1 and row <= self.h, "room: row out of bounds")
    local ttype = self:tileType(col, row)
    local tileInfo = self:tileInfo(col, row)
    Inv(tileInfo.pass ~= TilePass.Block, "room: touched tile not passable")
    Inv(tileInfo.pass ~= TilePass.Die, "room: death should have happened first.")

    if Lightable(ttype) then
        Inv(tileInfo.becomes ~= nil, "room: unknown diode type")
        self:setCell(col, row, tileInfo.becomes)
    end
end

---@class Song
---@field page integer
---@field track integer

---@type table<string, Song>
Songs = {
    Intro1 = {page=0, track=0},
    Intro2 = {page=0, track=1},
    Intro3 = {page=0, track=2},
    Intro4 = {page=0, track=3},
    Title = {page=0, track=4},
    Bgm1 = {page=1, track=0},
    Bgm2 = {page=1, track=1},
    Fanfare = {page=2, track=0},
    Bgm3 = {page=2, track=1},
    Bgm4 = {page=2, track=2}
}

---@type Song|nil
SongPlaying = nil

---@type Song|nil
SongQueued = nil

---@param song Song|nil
---@return nil
function QueueSong(song)
    -- play the given song
    SongQueued = song

    if not song then return end
    Pager.sync(PageMasks.Music, song.page, false)
    -- doesn't actually call 'music', because the page might not be right
end

---@return nil
function TickSong()
    if not SongQueued then return end
    local musicPage = Pager.pageStates[PageIds.Music + 1]
    if musicPage == SongQueued.page then
        SongPlaying = SongQueued
        SongQueued = nil
        music(SongPlaying.track, 0, 0, true)
    end
end

---@return nil
function StopSong()
    music()
    SongPlaying = nil
    SongQueued = nil
end

---Information needed to retrieve a room from the map
---@class RoomInfo
---@field pageNo integer
---@field x integer
---@field y integer
---@field w integer
---@field h integer
---@field name string

--- A level is a collection of rooms played in series
---@class Level
---@field specialCategory 'random'|nil
---@field seed integer|string|nil
---@field name string
---@field rooms integer[]
---@field bgm Song

RANDOM_ROOM_TILE_X = 210
RANDOM_ROOM_TILE_Y = 119

---@type RoomInfo[]
MapRooms = {
    {name='Entryway', pageNo=0, x=31, y=1, w=13, h=7},
    {name='Lemniscate', pageNo=0, x=45, y=1, w=13, h=12},
    {name='Beta', pageNo=0, x=80, y=1, w=8, h=13},
    {name='Roundabout', pageNo=0, x=60, y=1, w=19, h=11},
    {name='Backstep', pageNo=0, x=31, y=9, w=13, h=8},
    {name="Asclepios' Rod", pageNo=0, x=60, y=13, w=19, h=7},
    {name='Confusing Web', pageNo=0, x=80, y=15, w=14, h=11},
    {name='Coda', pageNo=0, x=45, y=14, w=13, h=12},

    {name='Spiraling Duck', pageNo=0, x=31, y=18, w=13, h=13},

    -- the random room is stored in the bottom right corner of the map
    {
        name = 'Random Room', --to be overwritten
        pageNo = 0, -- fixed
        x = RANDOM_ROOM_TILE_X, -- bottom corner (fixed)
        y = RANDOM_ROOM_TILE_Y, -- bottom corner (fixed)
        w = ROOM_MAX_WIDTH,     -- overwrite when randomly generating
        h = ROOM_MAX_HEIGHT,    -- overwrite when randomly generating
    }
}

---@type integer
RandomMapIndex = #MapRooms

---@type Level[]
Levels = {
    {
        name='Novitiate Halls',
        bgm=Songs.Bgm3,
        rooms = {1, 2, 3, 4, 5, 6, 7, 8}
    },

    {
        name='Circuitor Quarters',
        bgm=Songs.Bgm2,
        rooms = {9}
    },

    {
        name='Random Room(s)',
        rooms = {RandomMapIndex},
        bgm=Songs.Bgm1,
        specialCategory='random',
        seed=42
    }
}

RandomLevelIndex = #Levels

LevelBgms = {
    Songs.Bgm1,
    Songs.Bgm2,
    Songs.Bgm3,
    Songs.Bgm4
}

-- transition distribution for new random room tiles.
RandomTx = {
    forward = 100,
    left = 40,
    right = 40,
    back = 1,
}

-- RNG penalty factor for hugging an existing path
PATH_HUG_PEN = 0.75
-- RNG penalty factor for making floor tiles from diode3s
MAKE_FLOOR_PEN = 0.1

---@alias RangeInc {lo: integer, hi: integer} 

-- Difficulty is the length of the puzzle
---@type table<string, RangeInc>
RandomDiff = {
    Easy = {lo=30, hi=49},
    Medium = {lo=50, hi=99},
    Hard = {lo=100, hi=149},
    Dire = {lo=150, hi=250}
}

---@alias Dir [integer, integer]
---@type table<string, Dir>
Dirs = {
    N = {0, -1},
    E = {1, 0},
    S = {0, 1},
    W = {-1, 0}
}

DirsArr = {
    {0, -1},
    {1, 0},
    {0, 1},
    {-1, 0}
}

---@param dir Dir
---@return Dir
function RotLeft(dir)
    return {dir[2], -dir[1]}
end

---@param dir Dir
---@return Dir
function RotRight(dir)
    return {-dir[2], dir[1]}
end

---@param seed integer|string
---@return nil
function GenerateRandomRoom(seed, lenRange)
    local roomInfo = MapRooms[RandomMapIndex]
    if type(seed) == 'number' then
        roomInfo.name = string.format('Random %x', seed)
        math.randomseed(seed)
    elseif type(seed) == 'string' then
        error('for now, seed must be number. later hash it.')
    end
    local pathLen = math.random(lenRange.lo, lenRange.hi)

    local tlx = RANDOM_ROOM_TILE_X
    local tly = RANDOM_ROOM_TILE_Y

    -- touch count array. Will be used to generate map tiles later.
    local diodes = {}
    for r=1,ROOM_MAX_HEIGHT do
        diodes[r] = {}
        for c=1,ROOM_MAX_WIDTH do
            diodes[r][c] = 0
        end
    end

    local startCol = math.random(2, ROOM_MAX_WIDTH - 1)
    local startRow = math.random(2, ROOM_MAX_HEIGHT - 1)

    local minRow = startRow
    local minCol = startCol
    local maxRow = startRow
    local maxCol = startCol

    local curCol = startCol
    local curRow = startRow
    ---@type Dir
    local curDir = DirsArr[math.random(1,4)]

    for _=1,pathLen do
        diodes[curRow][curCol] = math.min(diodes[curRow][curCol] + 1, 4)

        local forwardDir = curDir
        local leftDir = RotLeft(curDir)
        local rightDir = RotRight(curDir)
        local backDir = RotLeft(leftDir)

        local forwardPos = {curCol + forwardDir[1], curRow + forwardDir[2]}
        local leftPos = {curCol + leftDir[1], curRow + leftDir[2]}
        local rightPos = {curCol + rightDir[1], curRow + rightDir[2]}
        local backPos = {curCol + backDir[1], curRow + backDir[2]}

        local forwardInBounds =
            forwardPos[1] >= 2 and forwardPos[1] <= ROOM_MAX_WIDTH - 1 and
            forwardPos[2] >= 2 and forwardPos[2] <= ROOM_MAX_HEIGHT - 1 and
            not (forwardPos[1] == startCol and forwardPos[2] == startRow)
        local leftInBounds =
            leftPos[1] >= 2 and leftPos[1] <= ROOM_MAX_WIDTH - 1 and
            leftPos[2] >= 2 and leftPos[2] <= ROOM_MAX_HEIGHT - 1 and
            not (leftPos[1] == startCol and leftPos[2] == startRow)
        local rightInBounds =
            rightPos[1] >= 2 and rightPos[1] <= ROOM_MAX_WIDTH - 1 and
            rightPos[2] >= 2 and rightPos[2] <= ROOM_MAX_HEIGHT - 1 and
            not (rightPos[1] == startCol and rightPos[2] == startRow)
        local backInBounds =
            backPos[1] >= 2 and backPos[1] <= ROOM_MAX_WIDTH - 1 and
            backPos[2] >= 2 and backPos[2] <= ROOM_MAX_HEIGHT - 1 and
            not (backPos[1] == startCol and backPos[2] == startRow)

        local leftNeigh = diodes[leftPos[2]][leftPos[1]] > 0
        local rightNeigh = diodes[rightPos[2]][rightPos[1]] > 0
        local backNeigh = diodes[backPos[2]][backPos[1]] > 0

        local forwardWeight = (forwardInBounds and 1 or 0) * RandomTx.forward
        local leftWeight = (leftInBounds and 1 or 0) * RandomTx.left
        local rightWeight = (rightInBounds and 1 or 0) * RandomTx.right
        local backWeight = (backInBounds and 1 or 0) * RandomTx.back

        if diodes[forwardPos[2]][forwardPos[1]] >= 3 then
            forwardWeight = forwardWeight * MAKE_FLOOR_PEN
        end
        if diodes[leftPos[2]][leftPos[1]] >= 3 then
            leftWeight = leftWeight * MAKE_FLOOR_PEN
        end
        if diodes[rightPos[2]][rightPos[1]] >= 3 then
            rightWeight = rightWeight * MAKE_FLOOR_PEN
        end
        if diodes[backPos[2]][backPos[1]] >= 3 then
            backWeight = backWeight * MAKE_FLOOR_PEN
        end

        if leftNeigh then
            leftWeight = leftWeight * PATH_HUG_PEN
        end
        if rightNeigh then
            rightWeight = rightWeight * PATH_HUG_PEN
        end
        if backNeigh then
            backWeight = backWeight * PATH_HUG_PEN
        end

        local total = forwardWeight + leftWeight + rightWeight + backWeight

        -- the only way this could happen is if the current tile is blocked on
        -- all sides. but even in a corner with the teleporter next to it there
        -- is still a way back.
        Inv(total > 0, "no move possible")

        local randomStep = math.random() * total
        if randomStep < forwardWeight then
            curCol = forwardPos[1]
            curRow = forwardPos[2]
        elseif randomStep < forwardWeight + leftWeight then
            curCol = leftPos[1]
            curRow = leftPos[2]
            curDir = RotLeft(curDir)
        elseif randomStep < forwardWeight + leftWeight + rightWeight then
            curCol = rightPos[1]
            curRow = rightPos[2]
            curDir = RotRight(curDir)
        else
            curCol = backPos[1]
            curRow = backPos[2]
            curDir = RotLeft(curDir)
            curDir = RotLeft(curDir)
        end

        minRow = math.min(minRow, curRow)
        minCol = math.min(minCol, curCol)
        maxRow = math.max(maxRow, curRow)
        maxCol = math.max(maxCol, curCol)
    end

    -- record room information
    roomInfo.x = tlx + minCol - 1 -- min col is 1 indexed, so subtract 1
    roomInfo.y = tly + minRow - 1 -- ditto
    roomInfo.w = maxCol - minCol + 1
    roomInfo.h = maxRow - minRow + 1

    -- construct a room
    local room = Room.new(roomInfo.name, roomInfo.w, roomInfo.h)
    for r=1, roomInfo.h do
        for c=1, roomInfo.w do
            -- subtract the bounding box from the original diode grid
            -- to map to tiles in the room structure
            local count = diodes[minRow + r - 1][minCol + c - 1]
            local tile =
                (count == 0) and TileType.Empty or
                (count == 1) and TileType.Diode1 or
                (count == 2) and TileType.Diode2 or
                (count == 3) and TileType.Diode3 or
                TileType.Floor
            room:setCell(c, r, tile)
        end
    end

    -- set the start and finish
    room:setCell(startCol - minCol + 1, startRow - minRow + 1, TileType.Start)
    room:setCell(curCol - minCol + 1, curRow - minRow + 1, TileType.Exit)

    -- future: snazz the room up?

    room:render(roomInfo.x, roomInfo.y)
end


function GenerateRandomLevel(seed)
    Inv(type(seed) == 'number', "seed must be number for now")
    math.randomseed(seed)

    local randLevel = Levels[RandomLevelIndex]
    randLevel.rooms = {
        RandomMapIndex,
        RandomMapIndex,
        RandomMapIndex,
        RandomMapIndex
    }
    randLevel.bgm = LevelBgms[math.random(1, #LevelBgms)]
    randLevel.seed = seed
end


---@param n integer
---@return Room
function LoadMapRoom(n)
    local info = MapRooms[n]
    Inv(info ~= nil, "room not found")
    Inv(Pager.pageStates[PageIds.Map + 1] == info.pageNo, 'wrong page loaded for room')
    return Room.fromMap(info.name, info.x, info.y, info.w, info.h)
end

SFX_MAX_VOL = 15
SfxChannel = 3

Sfx = {
    DiodeOn = 51,
    Step = 51,
    Zap = 50,
    TeleporterActive = 52,
    Spawn = 53,
    Leave = 54,
    Crouch = 55,
}

---@type table<TileType, integer>
FootFall = {
    [TileType.Floor] = 49,
    [TileType.Diode1] = 48,
    [TileType.Diode2] = 48,
    [TileType.Diode3] = 48,
}


---@class AnimBase
---@field sprId integer
---@field offx number # relative to center
---@field offy number # relative to bottom-most tile center
---@field chroma number|nil
---@field flipX boolean|nil

---@class AnimDelta
---@field sprId integer|nil
---@field offx number|nil
---@field offy number|nil
---@field chroma number|nil
---@field flipX boolean|nil

---@class AnimFrameDelta # changes to apply in current frame. Cannot remove fields.
---@field dur integer|nil # in ticks
---@field set table<string, AnimDelta>|nil # change base frame 

---@class AnimFrame
---@field dur integer
---@field bases table<string, AnimBase>

---@class Anim
---@field name string
---@field bases table<string, AnimBase>
---@field frames AnimFrame[]
---@field haltAtEnd boolean
---@field drawOrder string[]
Anim = {}


---@param name string
---@param bases table<string, AnimBase>
---@param deltas AnimFrameDelta[]
---@param defaultDur integer # the default frame duration
---@param haltAtEnd boolean|nil
---@param drawOrder string[]|nil
---@return Anim
function Anim.new(name, bases, deltas, defaultDur, haltAtEnd, drawOrder)
    local self = setmetatable({}, {__index = Anim})
    self.bases = bases
    self.name = name

    ---@type AnimFrame[]
    local frames = {}
    -- loop through frames and expand the delta encoding
    local curDur = defaultDur
    local curFrame = Clone(bases)
    for i=1, #deltas do
        Inv(curDur > 0, "anim: duration must exceed 0")
        local delta = deltas[i]
        if delta.dur ~= nil then
            curDur = delta.dur
        end
        if delta.set ~= nil then
            for partName, changes in pairs(delta.set) do
                local part = curFrame[partName]
                Inv(part ~= nil, 'anim: unknown part name in delta: ' .. partName)
                for key, val in pairs(changes) do
                    part[key] = val
                end
            end
        end
        table.insert(frames, {dur = curDur, bases = Clone(curFrame)})
    end

    self.frames = frames
    self.haltAtEnd = haltAtEnd or false

    if not drawOrder then
        self.drawOrder = {}
        for name, _ in pairs(bases) do
            table.insert(self.drawOrder, name)
        end
    else
        self.drawOrder = drawOrder
    end

    return self
end

---@type table<string, Anim>
Anims = {
    idleS = Anim.new(
        "idleS",
        {
            head = {
                sprId = 384,
                offx = 0,
                offy = 16,
                chroma = 0
            },
            body = {
                sprId = 400,
                offx = 0,
                offy = 8,
                chroma = 0,
            },
            ears = {
                sprId = 369,
                offx = 0,
                offy = 23,
                chroma = 0,
            }
        },
        {
            {},
            {
                set = {
                    body = {sprId = 433},
                    head = {offy = 15},
                    ears = {offy = 22}
                }
            }
        },
        30
    ),
    crouchS = Anim.new(
        "crouchS",
        {
            head = {
                sprId = 384,
                offx = 0,
                offy = 16,
                chroma = 0
            },
            body = {
                sprId = 400,
                offx = 0,
                offy = 8,
                chroma = 0,
            },
            ears = {
                sprId = 369,
                offx = 0,
                offy = 23,
                chroma = 0,
            }
        },
        {
            {},
            {
                set = {
                    head = {offy = 15},
                    ears = {offy = 22},
                    body = {sprId = 438},
                }
            },
            {
                set = {
                    head = {offy = 14},
                    ears = {offy = 21}
                }
            },
            {
                set = {
                    head = {offy = 13},
                    ears = {offy = 20}
                }
            },
            {
                set = {
                    head = {offy = 12},
                    ears = {offy = 19}
                }
            },
            {
                set = {
                    head = {offy = 11},
                    ears = {offy = 18},
                    body = {sprId = 439},
                }
            },
            {
                set = {
                    head = {offy = 10},
                    ears = {offy = 17},
                }
            },
            {
                set = {
                    head = {offy = 9},
                    ears = {offy = 16}
                }
            },
            {
                set = {
                    head = {offy = 8},
                    ears = {offy = 15}
                }
            }
        },
        2,
        true,
        {"body","head","ears"}
    )
    ,
    walkS = Anim.new(
        "walkS",
        {
            head = {
                sprId = 384,
                offx = 0,
                offy = 16,
                chroma = 0
            },
            body = {
                sprId = 400,
                offx = 0,
                offy = 8,
                chroma = 0
            },
            ears = {
                sprId = 368,
                offx = 0,
                offy = 23,
                chroma = 0
            }
        },
        {
            {},
            {
                set = {
                    head = {sprId = 385},
                    body = {sprId = 401, offy = 9},
                    ears = {sprId = 369},
                }
            },
            {
                set = {
                    head = {sprId = 384},
                    body = {sprId = 400, offy = 8},
                    ears = {sprId = 368},
                }
            },
            {
                set = {
                    head = {sprId = 385},
                    body = {sprId = 401, offy = 9, flipX = true},
                    ears = {sprId = 369},
                }
            }
        },
        10
    ),
    walkE = Anim.new(
        "walkE",
        {
            head = {
                sprId = 386,
                offx = 0,
                offy = 16,
                chroma = 0
            },
            body = {
                sprId = 402,
                offx = 0,
                offy = 8,
                chroma = 0
            },
            ears = {
                sprId = 370,
                offx = 0,
                offy = 23,
                chroma = 0
            }
        },
        {
            {},
            {
                set = {
                    head = {sprId = 387},
                    body = {sprId = 403, offy = 9},
                    ears = {sprId = 371},
                }
            },
            {
                set = {
                    head = {sprId = 386},
                    body = {sprId = 402, offy = 8},
                    ears = {sprId = 370},
                }
            },
            {
                set = {
                    head = {sprId = 387},
                    body = {sprId = 404, offy = 9},
                    ears = {sprId = 371},
                }
            }
        },
        10
    ),
    walkW = Anim.new(
        "walkW",
        {
            head = {
                sprId = 386,
                offx = 0,
                offy = 16,
                chroma = 0,
                flipX = true
            },
            body = {
                sprId = 402,
                offx = 0,
                offy = 8,
                chroma = 0,
                flipX = true
            },
            ears = {
                sprId = 370,
                offx = 0,
                offy = 23,
                chroma = 0,
                flipX = true
            }
        },
        {
            {},
            {
                set = {
                    head = {sprId = 387},
                    body = {sprId = 403, offy = 9},
                    ears = {sprId = 371},
                }
            },
            {
                set = {
                    head = {sprId = 386},
                    body = {sprId = 402, offy = 8},
                    ears = {sprId = 370},
                }
            },
            {
                set = {
                    head = {sprId = 387},
                    body = {sprId = 404, offy = 9},
                    ears = {sprId = 371},
                }
            }
        },
        10
    ),
    walkN = Anim.new(
        "walkN",
        {
            head = {
                sprId = 389,
                offx = 0,
                offy = 16,
                chroma = 0,
            },
            body = {
                sprId = 405,
                offx = 0,
                offy = 8,
                chroma = 0,
            },
            ears = {
                sprId = 373,
                offx = 0,
                offy = 23,
                chroma = 0,
            }
        },
        {
            {},
            {
                set = {
                    head = {sprId = 390},
                    body = {sprId = 406, offy = 9},
                    ears = {sprId = 374, offy = 24}
                }
            },
            {
                set = {
                    head = {sprId = 389},
                    body = {sprId = 405, offy = 8},
                    ears = {sprId = 373, offy = 23},
                }
            },
            {
                set = {
                    head = {sprId = 390},
                    body = {sprId = 406, offy = 9, flipX = true},
                    ears = {sprId = 374, offy = 24}
                }
            }
        },
        10
    ),
    die = Anim.new(
        "die",
        {
            head = {
                sprId = 416,
                offx = 0,
                offy = 16,
                chroma = 0
            },
            body = {
                sprId = 400,
                offx = 0,
                offy = 8,
                chroma = 0,
            },
            ears = {
                sprId = 368,
                offx = 0,
                offy = 23,
                chroma = 0,
            }
        },
        {
            {},
        },
        5
    ),
    leaveWarp = Anim.new(
        'leaveWarp',
        {
            hi = {
                sprId = 448,
                offx = 0,
                offy = 16,
                chroma = 0,
            },
            lo = {
                sprId = 464,
                offx = 0,
                offy = 8,
                chroma = 0
            }
        },
        {
            {},
            {
                set = {
                    hi = {sprId = 449},
                    lo = {sprId = 465}
                }
            },
            {
                set = {
                    hi = {sprId = 450},
                    lo = {sprId = 466}
                }
            },
            {
                set = {
                    hi = {sprId = 451},
                    lo = {sprId = 467}
                }
            }
        },
        5
    )
}

---@class AnimState
---@field anim Anim
---@field curFrame integer
---@field t integer
AnimState = {}

function AnimState.new(anim)
    local self = setmetatable({}, {__index = AnimState})
    self.anim = anim
    self.curFrame = 1
    self.t = 0
    return self
end

---@return nil
function AnimState:tick()
    local frame = self.anim.frames[self.curFrame]

    self.t = self.t + 1
    if self.t >= frame.dur then
        self.curFrame = self.curFrame + 1
        if self.curFrame > #self.anim.frames and not self.anim.haltAtEnd then
            self.curFrame = 1
        elseif self.curFrame > #self.anim.frames then
            self.curFrame = #self.anim.frames
        end
        self.t = 0
    end

    -- TODO: fix
end

---@return AnimFrame
function AnimState:currentFrameData()
    return self.anim.frames[self.curFrame]
end

---@class Slide
---@field sourceCol integer
---@field sourceRow integer
---@field destCol integer
---@field destRow integer
---@field t integer
---@field dur integer
Slide = {}

---@param sourceCol integer
---@param sourceRow integer
---@param destCol integer
---@param destRow integer
---@param dur integer
---@return Slide
function Slide.new(sourceCol, sourceRow, destCol, destRow, dur)
    local self = setmetatable({}, {__index = Slide})
    self.sourceCol = sourceCol
    self.sourceRow = sourceRow
    self.destCol = destCol
    self.destRow = destRow
    self.t = 0
    self.dur = dur
    self.retreat = false
    return self
end

---@return boolean
function Slide:finished()
    return self.t >= self.dur
end

---@return nil
function Slide:tick()
    if not self:finished() then
        self.t = self.t + 1
    end
end

---@return nil
function Slide:flip()
    self.sourceCol, self.destCol = self.destCol, self.sourceCol
    self.sourceRow, self.destRow = self.destRow, self.sourceRow
    self.t = self.dur - self.t
    self.retreat = not self.retreat
end

---@return number, number
function Slide:pos()
    Inv(self.dur > 0, "slide: zero duration is not allowed")
    Inv(self.t >= 0 and self.t <= self.dur, "slide: t out of bounds")
    local t = self.t / self.dur
    local col = self.sourceCol + (self.destCol - self.sourceCol) * t
    local row = self.sourceRow + (self.destRow - self.sourceRow) * t
    return col, row
end

---col offset, row offset (dest minus source)
---@return integer, integer
function Slide:dir()
    return self.destCol - self.sourceCol, self.destRow - self.sourceRow
end

---@class Entity
---@field col integer
---@field row integer
---@field w number # in tiles
---@field anim AnimState|nil
---@field slide Slide|nil
Entity = {}

---@param col integer
---@param row integer
---@param width number
---@return Entity
function Entity.new(col, row, width)
    local self = setmetatable({}, {__index = Entity})
    self.col = col
    self.row = row
    self.anim = nil
    self.w = width
    return self
end

function Entity:playAnim(anim)
    self.anim = AnimState.new(anim)
end

function Entity:tick()
    if self.anim then self.anim:tick() end
end

---@param destCol integer
---@param destRow integer
---@param dur integer
---@return nil
function Entity:startSlide(destCol, destRow, dur)
    self.slide = Slide.new(self.col, self.row, destCol, destRow, dur)
end

---@return number, number
function Entity:rowCol()
    local col, row
    if self.slide then
        col, row = self.slide:pos()
    else
        col, row = self.col, self.row
    end

    return col, row
end

---@param sx number # screenX
---@param sy number # screenY
---@return number, number
function Entity:baseTopLeftScreenCoords(sx, sy)
    local col, row = self:rowCol()
    local x = sx + (1 - self.w) * TILE_W / 2 + (col - 1) * TILE_W
    local y = sy - self.w * TILE_H / 2 + row * TILE_H
    return x, y
end

---@param sx number
---@param sy number
function Entity:draw(sx, sy)
    if not self.anim then return end
    local frameData = self.anim:currentFrameData()

    local entX, entY = self:baseTopLeftScreenCoords(sx, sy)

    for _, base in ipairs(self.anim.anim.drawOrder) do
        local base = frameData.bases[base]
        spr(
            base.sprId,
            entX + base.offx,
            entY - base.offy,
            base.chroma,
            1, base.flipX and 1 or 0
        )
    end
end

---@class AppState
AppState = {}

---@return nil
function AppState:enter()
end

--- called after enter, so enter can queue up state changes
---@return nil
function AppState:ready()

end

---@return nil
function AppState:leave()
end

---@return AppState|nil
function AppState:tick()
end

function AppState:draw()
end

---@alias MainMenuPhase 'title'|'options'|'new game'

---@class State_MainMenu : AppState
---@field titleText Text
---@field phase MainMenuPhase
---@field friendAnimT integer
State_MainMenu = setmetatable({}, {__index = AppState})

TITLE_FRIEND_SPR = 10
TITLE_FRIEND_TW = 4
TITLE_FRIEND_TH = 7
TITLE_FRIEND_PX = 160
TITLE_FRIEND_PY = 50

---@type integer[]
TITLE_FRIEND_FRAMES = {
    256,
    260,
    264,
    --268,
    368,
    372,
}

TITLE_FRIEND_HAT_YOFFS = {
    -1,
    0,
    -1,
    --
    0,
    -1,
}

TITLE_FRIEND_FPS = 5
TITLE_FRIEND_SPF = 1 / TITLE_FRIEND_FPS
TITLE_FRIEND_TICKS_PER_FRAME = TITLE_FRIEND_SPF * 60
TITLE_FRIEND_ANIM_PHASE = (#TITLE_FRIEND_FRAMES - 1) * TITLE_FRIEND_TICKS_PER_FRAME

TITLE_FRIEND_HAT_SPR = 133
TITLE_FRIEND_HAT_TW = 4
TITLE_FRIEND_HAT_TH = 4
TITLE_FRIEND_HAT_OFFX = -8
TITLE_FRIEND_HAT_OFFY = -8

TITLE_TILE_PAGE = 1

TITLE_WALL_SPR = 192
TITLE_WALL_TW = 4
TITLE_WALL_TH = 4
TITLE_WALL_PW = TITLE_WALL_TW * 8
TITLE_WALL_PH = TITLE_WALL_TH * 8
TITLE_WALL_V_T = 96
TITLE_WALL_U_L = 0
TITLE_WALL_V_B = 128
TITLE_WALL_U_R = 32

TITLE_WALL_TL_X, TITLE_WALL_TL_Y = 146, 72
TITLE_WALL_FAR_PLANE = 20
TITLE_WALL_BACK_DIST = 16
TITLE_WALL_FRONT_HEIGHT = 100
TITLE_WALL_BACK_HEIGHT = TITLE_WALL_FRONT_HEIGHT / TITLE_WALL_BACK_DIST
TITLE_WALL_FRONT_DIST = 1
TITLE_WALL_NEAR_PLANE = 0
TITLE_WALL_DEPTH = TITLE_WALL_FAR_PLANE - TITLE_WALL_NEAR_PLANE
TITLE_WALL_BL_X, TITLE_WALL_BL_Y =
    TITLE_WALL_TL_X,
    TITLE_WALL_TL_Y + TITLE_WALL_BACK_HEIGHT
TITLE_WALL_TR_X, TITLE_WALL_TR_Y = 240, 0
TITLE_WALL_BR_X, TITLE_WALL_BR_Y = TITLE_WALL_TR_X,
    TITLE_WALL_TR_Y + TITLE_WALL_FRONT_HEIGHT

TITLE_WALL_N_TEXTURE_SLICES = 16
TITLE_WALL_SLICE_DEPTH = (TITLE_WALL_BACK_DIST - TITLE_WALL_FRONT_DIST) / TITLE_WALL_N_TEXTURE_SLICES
TITLE_WALL_D_PER_TICK = TITLE_WALL_SLICE_DEPTH / TITLE_FRIEND_ANIM_PHASE

TITLE_TEXT_X = 24
TITLE_TEXT_Y = 20

function State_MainMenu.new()
    local self = setmetatable({}, {__index = State_MainMenu})

    self.titleText = Text.new('Diode Dungeon!')
    self.friendAnimT = 0

    return self
end

function State_MainMenu:enter()
    -- GenerateRandomLevel(128)
    GenerateRandomLevel(math.random(0xFFFF))

    Pager.sync(PageMasks.Tiles | PageMasks.Sprites, TITLE_TILE_PAGE, false)
    QueueSong(Songs.Title)
end

function State_MainMenu:leave()
end

function State_MainMenu:tick()
    if MouseLeftJustReleased then
        return State_InGame.new(Levels[3])
    end
    self.friendAnimT = (self.friendAnimT + 1) % TITLE_FRIEND_ANIM_PHASE
end

TITLE_WALL_WIDTH = TITLE_WALL_TR_X - TITLE_WALL_TL_X
TITLE_WALL_TOP_HEIGHT = -TITLE_WALL_TR_Y + TITLE_WALL_TL_Y
TITLE_WALL_BOT_HEIGHT = TITLE_WALL_BR_Y - TITLE_WALL_BL_Y
TITLE_WALL_FAR_INV = 1 / TITLE_WALL_BACK_DIST
TITLE_WALL_NEAR_INV = 1 / TITLE_WALL_FRONT_DIST
TITLE_WALL_INV_DIST = TITLE_WALL_NEAR_INV - TITLE_WALL_FAR_INV

---Draw a wall slice with the given near and far depth and proportion of uv
---coordinates
---@param farDepth number
---@param nearDepth number
---@param us number|nil # proportion of UV coordinates (default 100%)
function DrawWallSlice(farDepth, nearDepth, us)
    us = us or 1.0
    local qFar = 1 / farDepth
    local qNear = 1 / nearDepth
    local alphaFar = (qFar - TITLE_WALL_FAR_INV) / TITLE_WALL_INV_DIST
    local alphaNear = (qNear - TITLE_WALL_FAR_INV) / TITLE_WALL_INV_DIST

    local left = TITLE_WALL_TL_X + TITLE_WALL_WIDTH * alphaFar
    local right = TITLE_WALL_TL_X + TITLE_WALL_WIDTH * alphaNear
    local tly = TITLE_WALL_TL_Y - TITLE_WALL_TOP_HEIGHT * alphaFar
    local bly = TITLE_WALL_BL_Y + TITLE_WALL_BOT_HEIGHT * alphaFar
    local try = TITLE_WALL_TR_Y - TITLE_WALL_TOP_HEIGHT * alphaNear
    local bry = TITLE_WALL_BL_Y + TITLE_WALL_BOT_HEIGHT * alphaNear

    local dFar = 1 / alphaFar
    local dNear = 1 / alphaNear

    local leftU = 0
    local rightU = us * TITLE_WALL_PW

    ttri(
        left, tly,
        left, bly,
        right, try,
        leftU, TITLE_WALL_V_T,
        leftU, TITLE_WALL_V_B,
        rightU, TITLE_WALL_V_T,
        0, 16,
        dFar, dFar, dNear
    )

    ttri(
        left, bly,
        right, bry,
        right, try,
        leftU, TITLE_WALL_V_B,
        rightU, TITLE_WALL_V_B,
        rightU, TITLE_WALL_V_T,
        0, 16,
        dFar, dNear, dNear
    )
end


function State_MainMenu:draw()
    -- split wall into slices for texture repetition
    
    local dOff = TITLE_WALL_D_PER_TICK * self.friendAnimT + 0.01

    -- draw partial wall slice
    local partialFar = TITLE_WALL_FRONT_DIST + dOff
    local partialNear = TITLE_WALL_FRONT_DIST + 0.01
    local partialWidthProp = (partialFar - partialNear) / TITLE_WALL_SLICE_DEPTH
    local partialInvFar = 1 / partialFar
    local partialInvNear = 1 / partialNear
    local alphaPartialFar = (partialInvFar - TITLE_WALL_FAR_INV) / TITLE_WALL_INV_DIST
    local alphaPartialNear = (partialInvNear - TITLE_WALL_FAR_INV) / TITLE_WALL_INV_DIST
    local partialWidth = (partialFar - partialNear) / TITLE_WALL_DEPTH

    local partialSliceLeft = TITLE_WALL_TL_X + TITLE_WALL_WIDTH * alphaPartialFar
    local partialSliceRight = TITLE_WALL_TL_X + TITLE_WALL_WIDTH * alphaPartialNear
    local partialSliceTop = TITLE_WALL_TL_Y - TITLE_WALL_TOP_HEIGHT * alphaPartialNear
    local partialSliceBot = TITLE_WALL_BL_Y + TITLE_WALL_BOT_HEIGHT * alphaPartialNear
    local partialSliceTopFar = TITLE_WALL_TL_Y - TITLE_WALL_TOP_HEIGHT * alphaPartialFar
    local partialSliceBotFar = TITLE_WALL_BL_Y + TITLE_WALL_BOT_HEIGHT * alphaPartialFar

--[[
    ttri(
        partialSliceLeft, partialSliceTopFar,
        partialSliceLeft, partialSliceBotFar,
        partialSliceRight, partialSliceTop,
        TITLE_WALL_U_L, TITLE_WALL_V_T,
        TITLE_WALL_U_L, TITLE_WALL_V_B,
        TITLE_WALL_U_R, TITLE_WALL_V_T,
        0, 16,
        partialFar, partialFar, partialNear
    )

    tri(
        partialSliceRight, partialSliceBot,
        partialSliceRight, partialSliceTop,
        partialSliceLeft, partialSliceBotFar,
        Pal.Cyan
    )--]]

    DrawWallSlice(partialFar, partialNear, partialWidthProp)

    for slice=1,TITLE_WALL_N_TEXTURE_SLICES do
        local dSliceFar = TITLE_WALL_SLICE_DEPTH * (TITLE_WALL_N_TEXTURE_SLICES - slice + 1) + TITLE_WALL_FRONT_DIST + dOff
        local dInvFar = 1 / dSliceFar
        local dInvNear = 1 / (dSliceFar - TITLE_WALL_SLICE_DEPTH)
        local alphaSliceNear = (dInvNear - TITLE_WALL_FAR_INV) / TITLE_WALL_INV_DIST
        local alphaSliceFar = (dInvFar - TITLE_WALL_FAR_INV) / TITLE_WALL_INV_DIST

        local sliceLeft = TITLE_WALL_TL_X + TITLE_WALL_WIDTH * alphaSliceFar
        local sliceRight = TITLE_WALL_TL_X + TITLE_WALL_WIDTH * alphaSliceNear
        local sliceTopNear = TITLE_WALL_TL_Y - TITLE_WALL_TOP_HEIGHT * alphaSliceNear
        local sliceBotNear = TITLE_WALL_BL_Y + TITLE_WALL_BOT_HEIGHT * alphaSliceNear
        local sliceTopFar = TITLE_WALL_TL_Y - TITLE_WALL_TOP_HEIGHT * alphaSliceFar
        local sliceBotFar = TITLE_WALL_BL_Y + TITLE_WALL_BOT_HEIGHT * alphaSliceFar

        ttri(
            sliceLeft, sliceTopFar,
            sliceLeft, sliceBotFar,
            sliceRight, sliceTopNear,
            TITLE_WALL_U_L, TITLE_WALL_V_T,
            TITLE_WALL_U_L, TITLE_WALL_V_B,
            TITLE_WALL_U_R, TITLE_WALL_V_T,
            0, 16,
            dSliceFar, dSliceFar, dSliceFar - TITLE_WALL_SLICE_DEPTH
        )

        ttri(
            sliceRight, sliceTopNear,
            sliceLeft, sliceBotFar,
            sliceRight, sliceBotNear,
            TITLE_WALL_U_R, TITLE_WALL_V_T,
            TITLE_WALL_U_L, TITLE_WALL_V_B,
            TITLE_WALL_U_R, TITLE_WALL_V_B,
            0, 16,
            dSliceFar - TITLE_WALL_SLICE_DEPTH, dSliceFar, dSliceFar - TITLE_WALL_SLICE_DEPTH
        )
    end

    local friendFrame = math.min(#TITLE_FRIEND_FRAMES - 1, self.friendAnimT // TITLE_FRIEND_TICKS_PER_FRAME) + 1
    local friendFrameSpr = TITLE_FRIEND_FRAMES[friendFrame]

    spr(friendFrameSpr, TITLE_FRIEND_PX, TITLE_FRIEND_PY,
        Pal.Black, 1, 0, 0, TITLE_FRIEND_TW, TITLE_FRIEND_TH)
    spr(TITLE_FRIEND_HAT_SPR,
        TITLE_FRIEND_PX + TITLE_FRIEND_HAT_OFFX,
        TITLE_FRIEND_PY + TITLE_FRIEND_HAT_OFFY + TITLE_FRIEND_HAT_YOFFS[friendFrame],
        Pal.Black, 1, 0, 0, TITLE_FRIEND_HAT_TW, TITLE_FRIEND_HAT_TH)

    print(self.titleText.text, TITLE_TEXT_X, TITLE_TEXT_Y, Pal.Blue)
end

---@class Message
---@field text Text
---@field timeLeft integer
---@field color integer

---@type table<string, Message>
Messages = {
    Ouch = {text=Text.new("Ouch!"), timeLeft=60, color=Pal.Yellow},
    NotActive = {
        text=Text.new('Activate all diodes!'),
        timeLeft=60, color=Pal.Yellow
    }
}
---@alias Phase 'playing'|'dying'|'spawning'|'leaving'|'debrief'

---@class State_InGame : AppState
---@field room Room
---@field sx number
---@field sy number
---@field level Level
---@field levelNameText Text
---@field roomNo integer
---@field friend Entity
---@field phase Phase
---@field phaseTime integer
---@field attemptTime integer
---@field roomTime integer
---@field levelTime integer
---@field teleporterActiveTime integer|nil
---@field teleporterWarp Entity
---@field message Message|nil
---@field levelRestarts integer
---@field roomRestarts integer
---@field touchCount integer
State_InGame = setmetatable({}, {__index = AppState})

STATUS_H = TILE_H

INGAME_TILE_PAGE = 0

PAL_MAP_IDENTITY = {
    [0] = 0,    [1] = 1,    [2] = 2,    [3] = 3,
    [4] = 4,    [5] = 5,    [6] = 6,    [7] = 7,
    [8] = 8,    [9] = 9,    [10] = 10,  [11] = 11,
    [12] = 12,  [13] = 13,  [14] = 14,  [15] = 15,
}

PAL_MAP_SHOCKING = {}
for i=0, 15 do
    PAL_MAP_SHOCKING[i] = Pal.White
end
PAL_MAP_SHOCKING[Pal.White] = Pal.Black

---@param level Level
---@return State_InGame
function State_InGame.new(level)
    local self = setmetatable({}, {__index = State_InGame})
    self.level = level
    self.levelTime = 0
    self.levelNameText = Text.new(level.name)
    self.roomNo = 0
    self.levelRestarts = 0
    self.roomRestarts = 0
    self.touchCount = 0

    self.phase = 'playing'
    -- self.friend:playAnim(Anims.walkN)
    -- self:resetRoom()
    self:nextRoomOrFinishLevel()
    self:startSpawning()
    self:nowEntering()

    return self
end

function State_InGame:resetRoom()
    self.room = LoadMapRoom(self.level.rooms[self.roomNo])
    local tlx, tly = ScreenCoords(0, 0)
    self.room:render(tlx, tly)
    self.friend = Entity.new(self.room.startCol, self.room.startRow, 1)
    self.phaseTime = 0
    self.roomTime = 0
    self.teleporterActiveTime = nil
    self.teleporterWarp = Entity.new(self.room.exitCol, self.room.exitRow, 1)

    local roomPixW = self.room.w * TILE_W
    local roomPixH = self.room.h * TILE_H
    self.sx = (SCRN_W_px - roomPixW) / 2
    self.sy = (SCRN_H_px - roomPixH - STATUS_H) / 2
end

local DiffOrder = {
    RandomDiff.Easy,
    RandomDiff.Medium,
    RandomDiff.Hard,
    RandomDiff.Dire
}

local DiffNames = {
    'Easy',
    'Medium',
    'Hard',
    'Dire'
}

---@return AppState|nil
function State_InGame:nextRoomOrFinishLevel()
    self.touchCount = self.touchCount +
        (self.room and (self.room.maxTouches - self.room.touchesLeft) or 0)
    self.roomNo = self.roomNo + 1

    if self.roomNo > #self.level.rooms then
        return State_LevelComplete.new(
            self.level.name,
            self.levelTime,
            self.touchCount,
            self.levelRestarts
        )
    end

    -- self.phase = 'playing'
    -- self.room = LoadMapRoom(self.level.rooms[self.roomNo])
    local levelCatagory = self.level.specialCategory
    if levelCatagory and levelCatagory == 'random' then
        Inv(type(self.level.seed) == 'number', "seed must be number for now")
        GenerateRandomRoom(self.level.seed, DiffOrder[self.roomNo])
        local levelRoomNo = self.level.rooms[self.roomNo]
        local room = MapRooms[levelRoomNo]
        room.name = self.level.seed .. ": " .. DiffNames[self.roomNo]
    end

    self:resetRoom()
    self:startSpawning()
    self:nowEntering()
    self.roomRestarts = 0
end

---@return nil
function State_InGame:nowEntering()
    local curRoom = self.level.rooms[self.roomNo]
    self.message = {
        text=Text.new('Now entering ' .. MapRooms[curRoom].name),
        timeLeft=120, color=Pal.White
    }
end

function State_InGame:enter()
    math.randomseed(time())
    Pager.sync(PageMasks.Tiles | PageMasks.Sprites, INGAME_TILE_PAGE, false)
    QueueSong(LevelBgms[math.random(1, #LevelBgms)])
    -- QueueSong(Songs.Bgm4)
    -- Pager.sync(PageMasks.Music, Songs.Bgm3.page, false)
end

function State_InGame:ready()
    -- music(Songs.Bgm3.track, 0, 0, true)
end

function State_InGame:leave()
end

---@type table<string, integer>
Buttons = {
    Up = 0,
    Down = 1,
    Left = 2,
    Right = 3,
    A = 4,
    B = 5,
    X = 6,
    Y = 7,
}

CROUCH_KEY_1 = Buttons.X
CROUCH_KEY_2 = Buttons.B

---@type table<integer, [integer, integer]>
ButtonDirs = {
    [Buttons.Up] = {0, -1},
    [Buttons.Down] = {0, 1},
    [Buttons.Left] = {-1, 0},
    [Buttons.Right] = {1, 0},
    [CROUCH_KEY_1] = {0, 0},
    [CROUCH_KEY_2] = {0, 0},
}

-- map col -> row -> animation
---@type table<integer, table<integer, Anim>>
DirAnims = {
    [0] = {
        [1] = Anims.walkS,
        [-1] = Anims.walkN,
    },
    [1] = {
        [0] = Anims.walkE,
    },
    [-1] = {
        [0] = Anims.walkW,
    }
}

DIE_TIME = 60

function State_InGame:startDying()
    self.phase = 'dying'
    self.phaseTime = 0
    self.friend:playAnim(Anims.die)
    self.message = Clone(Messages.Ouch)
    self.roomRestarts = self.roomRestarts + 1
end

function State_InGame:startSpawning()
    self.phase = 'spawning'
    self.phaseTime = 0
    self.friend:playAnim(Anims.idleS)
    self.friend.col = self.room.startCol
    self.friend.row = self.room.startRow
    sfx(Sfx.Spawn, 'C-6', 60, SfxChannel, SFX_MAX_VOL)
end

function State_InGame:startLeaving()
    self.phase = 'leaving'
    self.phaseTime = 0
    self.friend:playAnim(Anims.idleS)
    self.levelRestarts = self.levelRestarts + self.roomRestarts
end

---@class NineSquare
---@field nw integer
---@field n integer
---@field ne integer
---@field e integer
---@field se integer
---@field s integer
---@field sw integer
---@field w integer
---@field center integer

---@type NineSquare
MenuNineSquare = {
    nw = 134,
    n = 135,
    ne = 136,
    e = 152,
    se = 168,
    s = 167,
    sw = 166,
    w = 150,
    center = 151
}

---@param tx number
---@param ty number
---@param clientCols number
---@param clientRows number
---@param ninesquare NineSquare
---@return nil
function RenderNinequareRect(tx, ty, clientCols, clientRows, ninesquare)
    mset(tx, ty, ninesquare.nw)
    mset(tx + clientCols + 1, ty, ninesquare.ne)
    mset(tx, ty + clientRows + 1, ninesquare.sw)
    mset(tx + clientCols + 1, ty + clientRows + 1, ninesquare.se)

    for col=tx + 1, tx + clientCols do
        mset(col, ty, ninesquare.n)
        mset(col, ty + clientRows + 1, ninesquare.s)
    end
    for row=ty + 1, ty + clientRows do
        mset(tx, row, ninesquare.w)
        mset(tx + clientCols + 1, row, ninesquare.e)
    end

    for row = ty + 1, ty + clientRows do
        for col = tx + 1, tx + clientCols do
            mset(col, row, ninesquare.center)
        end
    end
end

-- Draw directly over top left screen. Remember: use this screen for 
-- menus and status, etc.
DEBRIEF_CLIENT_W = 20
DEBRIEF_CLIENT_H = 7
DEBRIEF_W = DEBRIEF_CLIENT_W + 2
DEBRIEF_H = DEBRIEF_CLIENT_H + 2
DEBRIEF_TX, DEBRIEF_TY = ScreenCoords(7, 7) -- use bottom right screen for it
DEBRIEF_SX = (SCRN_W_px - DEBRIEF_W * TILE_W) / 2
DEBRIEF_SY = (SCRN_H_px - DEBRIEF_H * TILE_H) / 2

function State_InGame:startDebrief()
    RenderNinequareRect(
        DEBRIEF_TX, DEBRIEF_TY,
        DEBRIEF_CLIENT_W, DEBRIEF_CLIENT_H,
        MenuNineSquare
    )

    self.phase = 'debrief'
    self.levelTime = self.levelTime + self.roomTime
end

MOVE_SLIDE_DUR = 13
MOUSE_DEAD_ZONE = TILE_W / 4

---@return number, number # col, row
function State_InGame:getInputDir()
    local colDir, rowDir = 0, 0
    for _, id in pairs(Buttons) do
        local move = btn(id)
        if not move then goto continue end
        local dir = ButtonDirs[id]
        if not dir then goto continue end

        colDir = colDir + dir[1]
        rowDir = rowDir + dir[2]

        ::continue::
    end

    -- now check touch
    if colDir == 0 and rowDir == 0 and MouseLeft then
        -- calculate dot product for mouse vector relative
        -- to friend versus cardinal directions to get a move direction
        local dx = MouseX - self.sx - (self.friend.col - 1) * TILE_W
        local dy = MouseY - self.sy - (self.friend.row - 1) * TILE_H
        local adx = math.abs(dx)
        local ady = math.abs(dy)

        if adx > MOUSE_DEAD_ZONE or ady > MOUSE_DEAD_ZONE then
            if adx > ady then
                colDir = dx > 0 and 1 or -1
            elseif ady > adx then
                rowDir = dy > 0 and 1 or -1
            end
        end
    end

    if colDir ~= 0 and rowDir ~= 0 then
        colDir, rowDir = 0, 0
    end


    return colDir, rowDir
end

-- this feature is honestly kind of annoying
-- but so is not having it.
SLIDE_CANCEL_DUR = 2 * MOVE_SLIDE_DUR / 3


function MouseInRegion(x, y, w, h)
    return
        MouseX >= x and MouseX <= x + w and
        MouseY >= y and MouseY <= y + h
end

function State_InGame:tickPlaying()
    local colDir, rowDir = self:getInputDir()

    local crouch =
        btn(CROUCH_KEY_1) or btn(CROUCH_KEY_2) or
        MouseInRegion(
            CROUCH_BUTTON_X, CROUCH_BUTTON_Y,
            CROUCH_BUTTON_W, CROUCH_BUTTON_H) and MouseLeft

    if crouch then
        colDir = 0
        rowDir = 0
    end

    local destCol = colDir + self.friend.col
    local destRow = rowDir + self.friend.row

    -- keep showing "not active yet" message until we step off teleporter
    if  self.message and self.message.text == Messages.NotActive.text and
    self.room:tileType(self.friend.col, self.friend.row) == TileType.Exit
    then
        self.message.timeLeft = Messages.NotActive.timeLeft
    end

    local maybeDest = self.room:tileInfo(destCol, destRow)

    if (colDir ~= 0 or rowDir ~= 0) and
        maybeDest:enterable() and
        not self.friend.slide and
        not crouch
    then
        self.friend:startSlide(destCol, destRow, MOVE_SLIDE_DUR)
    end
    local s = self.friend.slide

    local animColDir = (s and (s.destCol - self.friend.col)) or colDir
    local animRowDir = (s and (s.destRow - self.friend.row)) or rowDir
    local anim = (DirAnims[animColDir] or {})[animRowDir] or
        (crouch and Anims.crouchS or Anims.idleS)
    if not self.friend.anim or anim ~= self.friend.anim.anim then
        self.friend:playAnim(anim)
        if anim == Anims.crouchS then
            sfx(Sfx.Crouch, 'C-4', 60, SfxChannel)
        end
    end
    --if s and (destCol ~= s.destCol or destRow ~= s.destRow) then
    --    self.friend.slide = nil
    --    s = nil
    --end

    local slideCanComplete = not not s

    self.friend:tick()

    if s then
        s:tick()
        if s:finished() then
            self.friend.row = s.destRow
            self.friend.col = s.destCol
            self.friend.slide = nil
        end
    end

    local slideCompleted = slideCanComplete and self.friend.slide == nil

    if slideCompleted then
        local newTile = self.room:tileType(self.friend.col, self.friend.row)
        local newInfo = TileMeta[newTile]
        local deadly = newInfo.pass == TilePass.Die

        if Lightable(newTile) and not deadly then
            self.room:touch(self.friend.col, self.friend.row)
            -- sfx(Sfx.DiodeOn, 'C-3', 60, SfxChannel, 4)
        end
        local teleporterEligible = self.room.touchesLeft <= 0

        if deadly then
            self:startDying()
            sfx(Sfx.Zap, 'C-3', 60, SfxChannel, SFX_MAX_VOL)
        elseif newTile == TileType.Exit and not teleporterEligible then
            sfx(Sfx.Zap, 'C-3', 20, SfxChannel, SFX_MAX_VOL)
            -- don't clone because we test for identity of 'text'
            self.message = {
                text = Messages.NotActive.text,
                timeLeft = Messages.NotActive.timeLeft,
                color = Messages.NotActive.color
            }
        else
            -- sfx(Sfx.Step, 'C-4', 60, SfxChannel, SFX_MAX_VOL)
        end

        if not self.teleporterActiveTime and teleporterEligible then
            sfx(Sfx.TeleporterActive, 'C-5', 120, SfxChannel, SFX_MAX_VOL)
            self.teleporterActiveTime = 0
            self.room:makeTilesSafe()
            self.teleporterWarp:playAnim(Anims.leaveWarp)
        elseif self.teleporterActiveTime and newTile == TileType.Exit then
            sfx(Sfx.Leave, 'C-5', 120, SfxChannel, SFX_MAX_VOL)
            self:startLeaving()
        end
    end

    if self.teleporterActiveTime then 
        self.teleporterActiveTime = (self.teleporterActiveTime + 1) % TELEPORTER_ACTIVE_PHASE
        local exitWorldCol, exitWorldRow = self.room:roomCoordsToWorld(self.room.exitCol, self.room.exitRow)

        if self.teleporterActiveTime == TELEPORTER_ACTIVE_LO_TIME then
            mset(exitWorldCol, exitWorldRow, TileGraphicsExtra.ExitFlash)
        elseif self.teleporterActiveTime == 0 then
            mset(exitWorldCol, exitWorldRow, TileGraphics[TileType.Exit])
        end
    end

    self.roomTime = self.roomTime + 1

    if self.message then
        self.message.timeLeft = self.message.timeLeft - 1
        if self.message.timeLeft <= 0 then self.message = nil end
    end
end

DYING_PAL_SWAP_PHASE = 5

function State_InGame:tickDying()
    self.friend:tick()

    if self.phaseTime >= DIE_TIME then
        self:startSpawning()
    end
end

SPAWN_TIME = 30
LEAVE_TIME = 60

function State_InGame:startPlaying()
    self:resetRoom()
    self.phase = 'playing'
    self.phaseTime = 0
end


SPAWNING_PAL_SWAP_PHASE = 5


function State_InGame:tickSpawning()
    if self.phaseTime >= SPAWN_TIME then
        self:startPlaying()
    end
end

function State_InGame:tickLeaving()
    self.teleporterWarp:tick()

    if self.phaseTime >= LEAVE_TIME then
        self:startDebrief()
    end
end

---@return AppState|nil
function State_InGame:tickDebrief()
    if MouseLeftJustReleased or btnp() > 0 or keyp() then
        return self:nextRoomOrFinishLevel()
    end
end

Keys = {
    L = 12,
    Shift = 64,
}

---@alias InGameCheat 'skip_level'
---@return InGameCheat|nil
function State_InGame:checkCheat()
    if not CheatsEnabled then return end

    if key(Keys.Shift) and keyp(Keys.L) then
        return 'skip_level'
    end
end

function State_InGame:tick()
    local returnState = nil

    local cheat = self:checkCheat()
    if cheat == 'skip_level' then
        return self:nextRoomOrFinishLevel()
    end

    if self.phase == 'playing' then
        self:tickPlaying()
    elseif self.phase == 'dying' then
        self:tickDying()
    elseif self.phase == 'spawning' then
        self:tickSpawning()
    elseif self.phase == 'leaving' then
        self:tickLeaving()
    elseif self.phase == 'debrief' then
        returnState = self:tickDebrief()
    else
        error('Unknown phase: ' .. tostring(self.phase))
    end

    self.phaseTime = self.phaseTime + 1
    return returnState
end

CROUCH_BUTTON_W = TILE_W * 7
CROUCH_BUTTON_H = TILE_H + 2
CROUCH_BUTTON_X = 0
CROUCH_BUTTON_Y = SCRN_H_px - CROUCH_BUTTON_H

TELEPORT_POWER_BAR_WIDTH_PROP = 0.7
TELEPORT_POWER_BAR_HEIGHT = TILE_H - 2
TELEPORT_POWER_BAR_Y = SCRN_H_px - TILE_H + (TILE_H - TELEPORT_POWER_BAR_HEIGHT) / 2
TELEPORT_POWER_BAR_WIDTH = SCRN_W_px * TELEPORT_POWER_BAR_WIDTH_PROP
TELEPORT_POWER_BAR_X =
    (SCRN_W_px - TELEPORT_POWER_BAR_WIDTH) / 2
    + CROUCH_BUTTON_W + CROUCH_BUTTON_X

TELEPORTER_ACTIVE_PHASE = 30
TELEPORTER_ACTIVE_LO_COLOR = Pal.Lime
TELEPORTER_ACTIVE_HI_COLOR = Pal.LtGray
TELEPORTER_ACTIVE_LO_TIME = TELEPORTER_ACTIVE_PHASE >> 1
TELEPORTER_ACTIVE_TEXT = 'TELEPORTER ACTIVE!'
TELEPORTER_ACTIVE_TEXT_W = print(TELEPORTER_ACTIVE_TEXT, SCRN_W_px, SCRN_H_px)
TELEPORTER_ACTIVE_POS_Y = TELEPORT_POWER_BAR_Y
TELEPORTER_ACTIVE_POS_X = TELEPORT_POWER_BAR_X +
    (TELEPORT_POWER_BAR_WIDTH - TELEPORTER_ACTIVE_TEXT_W) / 2

---@param percentFull number
function State_InGame:drawStatusBar(percentFull)    
    if self.teleporterActiveTime then
        local loCycle = self.teleporterActiveTime < TELEPORTER_ACTIVE_LO_TIME
        local teleporterActiveTextColor = loCycle and TELEPORTER_ACTIVE_LO_COLOR or TELEPORTER_ACTIVE_HI_COLOR
        print(TELEPORTER_ACTIVE_TEXT, TELEPORTER_ACTIVE_POS_X, TELEPORTER_ACTIVE_POS_Y, teleporterActiveTextColor)
    elseif self.message then
        local msgX = TELEPORT_POWER_BAR_X + (TELEPORT_POWER_BAR_WIDTH - self.message.text.w)/2
        print(self.message.text.text,
            msgX, TELEPORT_POWER_BAR_Y, self.message.color)
    else
        rect(
            TELEPORT_POWER_BAR_X,
            TELEPORT_POWER_BAR_Y,
            TELEPORT_POWER_BAR_WIDTH,
            TELEPORT_POWER_BAR_HEIGHT,
            Pal.Gray
        )
        rect(
            TELEPORT_POWER_BAR_X + 1,
            TELEPORT_POWER_BAR_Y + 1,
            (TELEPORT_POWER_BAR_WIDTH - 1) * percentFull,
            TELEPORT_POWER_BAR_HEIGHT - 2,
            Pal.Green
        )
    end

    -- draw crouch command button
    rect(
        CROUCH_BUTTON_X,
        CROUCH_BUTTON_Y,
        CROUCH_BUTTON_W,
        CROUCH_BUTTON_H,
        Pal.DrkGray
    )
    print('Crouch (X)', CROUCH_BUTTON_X + 3, CROUCH_BUTTON_Y + 2, Pal.White)
end

function State_InGame:drawDebrief()
    map(DEBRIEF_TX, DEBRIEF_TY, DEBRIEF_W, DEBRIEF_H, DEBRIEF_SX, DEBRIEF_SY)
    local levelCompleteT = string.format('%s complete!', self.room.name)
    local x = DEBRIEF_SX + TILE_W
    local y = DEBRIEF_SY + TILE_H
    print(levelCompleteT, x, y, Pal.White)
    y = y + TILE_H
    print('Room time: '..FormatTimeDuration(self.roomTime), x, y, Pal.White)
    y = y + TILE_H
    print('Level time: '..FormatTimeDuration(self.levelTime), x, y, Pal.White)
    y = y + TILE_H
    print('Diodes touched: '..
        ToS(self.room.maxTouches - self.room.touchesLeft), x, y, Pal.White)
    y = y + TILE_H
    print('Room restarts: '..ToS(self.roomRestarts), x, y, Pal.White)
    y = y + 2 * TILE_H
    print('Press any key or click/tap anywhere...', x, y, Pal.White, false, 1, true)
end

function State_InGame:draw()
    local tlx, tly = self.room.tlx, self.room.tly
    local sx, sy = self.sx, self.sy
    map(tlx, tly, self.room.w, self.room.h, sx, sy)

    if self.phase == 'debrief' then
        self:drawDebrief()
        return
    end

    if  self.phase == 'dying' and self.phaseTime % DYING_PAL_SWAP_PHASE == 0 or
        self.phase == 'spawning' and self.phaseTime % SPAWNING_PAL_SWAP_PHASE == 0
    then
        for i=0, 15 do
            PalMapPoke(i, PAL_MAP_SHOCKING[i])
        end
    end

    if self.phase == 'leaving' then
        self.teleporterWarp:draw(sx, sy)
    end

    if self.phase == 'spawning' or self.phase == 'leaving' then
        local spawnOffY = 0
        for _, frame in pairs(self.friend.anim.anim.bases) do
            spawnOffY = math.max(spawnOffY, frame.offy)
        end
        local entBaseX, entBaseY = self.friend:baseTopLeftScreenCoords(sx, sy)
        local time = self.phase == 'spawning' and SPAWN_TIME or LEAVE_TIME
        local spawnAmount = self.phaseTime / time
        spawnAmount = self.phase == 'spawning' and spawnAmount or (1 - spawnAmount)
        local spawnH = spawnOffY * spawnAmount
        local spawnY = self.phase == 'spawning' and (entBaseY - spawnOffY) or (entBaseY - spawnOffY)

        clip(entBaseX, spawnY, self.friend.w * TILE_W, spawnH)
    end

    self.friend:draw(sx, sy)

    if self.phase == 'spawning' or self.phase == 'leaving' then
        clip()
    end

    for i=0, 15 do
        PalMapPoke(i, PAL_MAP_IDENTITY[i])
    end

    local touchProp = 1
    if self.room.maxTouches > 0 then
        touchProp = (self.room.maxTouches - self.room.touchesLeft) /
            self.room.maxTouches
    end
    self:drawStatusBar(touchProp)
end

---@class State_LevelComplete : AppState
---@field levelComplete Text
---@field levelName Text
---@field timeTaken Text
---@field timeTakenAmount Text
---@field diodesTouched Text
---@field diodesTouchedAmount Text
---@field nRestarts Text
---@field nRestartsAmount Text
---@field pressAnything Text
---@field stateTime integer
State_LevelComplete = setmetatable({}, {__index = AppState})

---@param levelName string
---@param timeTaken integer
---@param diodesTouched integer
---@param nRestarts integer
---@return State_LevelComplete
function State_LevelComplete.new(levelName, timeTaken, diodesTouched, nRestarts)
    local self = setmetatable({}, {__index = State_LevelComplete})
    self.levelComplete = Text.new("Level Complete: ")
    self.levelName = Text.new(levelName)
    self.timeTaken = Text.new("Time Taken: ")
    self.timeTakenAmount = Text.new(FormatTimeDuration(timeTaken))
    self.diodesTouched = Text.new("Diode Touches: ")
    self.diodesTouchedAmount = Text.new(ToS(diodesTouched))
    self.nRestarts = Text.new("Restarts: ")
    self.nRestartsAmount = Text.new(ToS(nRestarts))
    self.pressAnything = Text.new("Click or press any button")
    self.stateTime = 0
    return self
end

function State_LevelComplete:enter()
    QueueSong(Songs.Fanfare)
end

function State_LevelComplete:leave()
end

LEVEL_COMPLETE_PRESS_ANYTHING_PHASE = 60
function State_LevelComplete:tick()
    self.stateTime = (self.stateTime + 1) % (LEVEL_COMPLETE_PRESS_ANYTHING_PHASE * 2)
    if self.stateTime > LEVEL_COMPLETE_PRESS_ANYTHING_PHASE and
        (MouseLeftJustReleased or keyp() or btnp() > 0)
    then
        return State_MainMenu.new()
    end
end
    
LEVEL_COMPLETE_TITLE_OFFY = 24

function State_LevelComplete:draw()
    print(self.levelComplete.text,
        (SCRN_W_px - self.levelComplete.w) / 2,
        LEVEL_COMPLETE_TITLE_OFFY, Pal.White)
    local offY = LEVEL_COMPLETE_TITLE_OFFY + TILE_H
    print(self.levelName.text, (SCRN_W_px - self.levelName.w) / 2, offY, Pal.White)
    offY = offY + TILE_H * 2
    local timeTakenX = (SCRN_W_px - self.timeTaken.w - self.timeTakenAmount.w) / 2
    print(self.timeTaken.text, timeTakenX, offY, Pal.White)
    print(self.timeTakenAmount.text, timeTakenX + self.timeTaken.w, offY, Pal.Yellow)
    offY = offY + TILE_H
    print(self.diodesTouched.text, timeTakenX, offY, Pal.White)
    print(self.diodesTouchedAmount.text, timeTakenX + self.diodesTouched.w, offY, Pal.Green)
    offY = offY + TILE_H
    print(self.nRestarts.text, timeTakenX, offY, Pal.White)
    print(self.nRestartsAmount.text, timeTakenX + self.nRestarts.w, offY, Pal.Orange)

    offY = offY + 6*TILE_H
    if self.stateTime % LEVEL_COMPLETE_PRESS_ANYTHING_PHASE
        < LEVEL_COMPLETE_PRESS_ANYTHING_PHASE / 2
    then
        print(
            self.pressAnything.text,
            (SCRN_W_px - self.pressAnything.w) / 2,
            offY, Pal.White)
    end
end


---@type AppState
CurrentState = State_MainMenu.new()
--CurrentState = State_LevelComplete.new(0,0,0)

---@type AppState|nil
PendingState = CurrentState

---@param newState AppState
---@return nil
function AppStateEnter(newState)
    CurrentState:leave()
    PendingState = newState
    PendingState:enter()
end

---@return nil
function AppStateReady()
    PendingState:ready()
    CurrentState = PendingState
    PendingState = nil
end

function BOOT()
    CurrentState:enter()
end

function TIC()
    Tic = Tic + 1
    TickMouse()
    Pager.tick()
    TickSong()
    -- starvation impossible because we tick first
    -- the state runs on any frame the pager is drained
    -- if state enqueus, it doesn't run until the pages are switched


    if not Pager.busy() then
        if PendingState then
            AppStateReady()
            goto continue
        else
            local newState = CurrentState:tick()
            if newState then
                AppStateEnter(newState)
                goto continue
            end
        end
    else
        -- Pager is busy, skip ticking the current state
        -- (this avoids a black flicker from cls)
        goto continue
    end

    cls(Pal.Black)
    CurrentState:draw()

    ::continue::
end


-- UNIT TESTS
RunTests = true

function TestRoomSetCell()
    local mapCol, mapRow = 0, 0
    local room = Room.new('test', 1, 1)

    room:render(mapCol, mapRow)
    room:setCell(1, 1, TileType.Diode2)

    assert(room:tileType(1, 1) == TileType.Diode2,
        "test: Room:setCell updates room data")
    assert(mget(mapCol, mapRow) == TileGraphics[TileType.Diode2],
        "test: Room:setCell updates map graphics")
end

function TestRoomTouch()
    local mapCol, mapRow = 0, 0
    local room = Room.new('test', 1, 1)

    room:render(mapCol, mapRow)
    room:setCell(1, 1, TileType.Diode3)

    local expectedTypes = {
        TileType.Diode2,
        TileType.Diode1,
        TileType.DiodeOn,
    }
    for _, expectedType in ipairs(expectedTypes) do
        room:touch(1, 1)
        assert(room:tileType(1, 1) == expectedType,
            "test: Room:touch advances the diode chain to " .. ToS(expectedType))
        assert(mget(mapCol, mapRow) == TileGraphics[expectedType],
            "test: Room:touch renders diode type " .. ToS(expectedType))
    end
end

function TestSteppingOnActivatedDiodeStartsDeath()
    local mapCol, mapRow = 0, 0
    -- constructor renders its own room at map (0,0), so the test room must render after it
    local state = State_InGame.new(Levels[1])
    local room = Room.new('test room', 2, 1)
    room:render(mapCol, mapRow)
    room:setCell(2, 1, TileType.DiodeOn)

    state.room = room
    state.friend = Entity.new(1, 1, 1)
    state.phase = 'playing'
    state.phaseTime = 0
    local old = state.getInputDir

    function state:getInputDir() return 1, 0 end
    for _ = 1, MOVE_SLIDE_DUR do
        state:tickPlaying()
        if state.phase ~= 'playing' then break end
    end

    state.getInputDir = old

    assert(state.friend.col == 2 and state.friend.row == 1,
        'test: player completes the step onto the activated diode, got col '
        .. ToS(state.friend.col) .. ' row ' .. ToS(state.friend.row)
        .. ' phase ' .. ToS(state.phase)
        .. ' slide ' .. ToS(state.friend.slide)
        .. ' target ' .. ToS(state.room:tileType(2, 1))
        .. ' enterable ' .. ToS(state.room:tileInfo(2, 1):enterable()))
    assert(state.phase == 'dying',
        'test: stepping on an activated diode starts the death phase')
end

local TEST_MAP_COL, TEST_MAP_ROW = 0, 0

local WallNeighborCases = {
    {name = 'north', bit = NeighBits.North, col = 2, row = 1, opposite = NeighBits.South},
    {name = 'east',  bit = NeighBits.East,  col = 3, row = 2, opposite = NeighBits.West},
    {name = 'south', bit = NeighBits.South, col = 2, row = 3, opposite = NeighBits.North},
    {name = 'west',  bit = NeighBits.West,  col = 1, row = 2, opposite = NeighBits.East},
}

function TestWallAutotileMasks()
    for bits=0,15 do
        local room = Room.new('test room', 3, 3)
        room.cells[2][2] = TileType.Wall

        for _, neighbor in ipairs(WallNeighborCases) do
            if (bits & neighbor.bit) ~= 0 then
                room.cells[neighbor.row][neighbor.col] = TileType.Wall
            end
        end

        room:render(TEST_MAP_COL, TEST_MAP_ROW)
        assert(mget(TEST_MAP_COL + 1, TEST_MAP_ROW + 1) == WallGraphics[bits],
            'test: wall autotile resolves mask ' .. ToS(bits))
    end
end

function TestRoomSetCellRefreshesWallNeighbors()
    -- Exercise every combination of walls directly beside the changed cell.
    for mask=0,15 do
        local room = Room.new('test room', 3, 3)
        for _, neighbor in ipairs(WallNeighborCases) do
            if (mask & neighbor.bit) ~= 0 then
                room:setCell(neighbor.col, neighbor.row, TileType.Wall)
            end
        end
        room:render(TEST_MAP_COL, TEST_MAP_ROW)

        room:setCell(2, 2, TileType.Wall)
        assert(mget(TEST_MAP_COL + 1, TEST_MAP_ROW + 1) == WallGraphics[mask],
            'test: adding a wall resolves neighbor mask ' .. ToS(mask))
        for _, neighbor in ipairs(WallNeighborCases) do
            if (mask & neighbor.bit) ~= 0 then
                assert(mget(TEST_MAP_COL + neighbor.col - 1, TEST_MAP_ROW + neighbor.row - 1)
                        == WallGraphics[neighbor.opposite],
                    'test: adding a wall refreshes the ' .. neighbor.name .. ' neighbor')
            end
        end

        room:setCell(2, 2, TileType.Empty)
        assert(mget(TEST_MAP_COL + 1, TEST_MAP_ROW + 1) == TileGraphics[TileType.Empty],
            'test: removing a wall updates its map graphic')
        for _, neighbor in ipairs(WallNeighborCases) do
            if (mask & neighbor.bit) ~= 0 then
                assert(mget(TEST_MAP_COL + neighbor.col - 1, TEST_MAP_ROW + neighbor.row - 1)
                        == WallGraphics[0],
                    'test: removing a wall refreshes the ' .. neighbor.name .. ' neighbor')
            end
        end
    end

    -- A neighboring wall can also connect to walls beyond the changed cell.
    -- Vary its other three sides (4 directions x 8 patterns); the 5x5 room
    -- keeps all of those positions inside the room for every direction.
    for _, neighbor in ipairs(WallNeighborCases) do
        -- Shift the direction cases from their (2,2) center to room center (3,3).
        local targetCol = neighbor.col + 1
        local targetRow = neighbor.row + 1
        -- consider all combinations of the other 3 walls around the neighbor but 
        -- not including the center of the 5x5 room
        for mask=0,7 do
            local room = Room.new('test room', 5, 5)
            room:setCell(targetCol, targetRow, TileType.Wall)

            -- mask packs the three non-center sides; otherBits holds their actual NeighBits.
            local otherBits = 0
            local maskBit = 0
            for _, otherNeighbor in ipairs(WallNeighborCases) do
                if otherNeighbor.bit ~= neighbor.opposite then
                    local offsetCol = otherNeighbor.col - 2
                    local offsetRow = otherNeighbor.row - 2
                    if (mask & (1 << maskBit)) ~= 0 then
                        room:setCell(
                            targetCol + offsetCol,
                            targetRow + offsetRow,
                            TileType.Wall
                        )
                        otherBits = otherBits | otherNeighbor.bit
                    end
                    -- Advance the mask index for the next neighbor not facing the center.
                    maskBit = maskBit + 1
                end
            end

            room:render(TEST_MAP_COL, TEST_MAP_ROW)
            room:setCell(3, 3, TileType.Wall)
            -- Adding the center wall should add only its connection to the target's mask.
            assert(mget(TEST_MAP_COL + targetCol - 1, TEST_MAP_ROW + targetRow - 1)
                    == WallGraphics[otherBits | neighbor.opposite],
                'test: adding a wall preserves the ' .. neighbor.name .. ' neighbor mask ' .. ToS(mask))

            room:setCell(3, 3, TileType.Empty)
            -- Removing it should leave the target's other three connections intact.
            assert(mget(TEST_MAP_COL + targetCol - 1, TEST_MAP_ROW + targetRow - 1)
                    == WallGraphics[otherBits],
                'test: removing a wall preserves the ' .. neighbor.name .. ' neighbor mask ' .. ToS(mask))
        end
    end
end

RunTests = false
if RunTests then
    Orig = {
        sfx = sfx
    }
    -- stubs
    sfx = function() end -- no sounds should play during test

    TestRoomSetCell()
    TestRoomTouch()
    TestSteppingOnActivatedDiodeStartsDeath()
    TestWallAutotileMasks()
    TestRoomSetCellRefreshesWallNeighbors()
    trace('unit tests passed')

    sfx = Orig.sfx
end

-- <TILES>
-- 018:0000000000000000000440000044440000444400000440000000000000000000
-- 032:000000000fffffff0fffffff0fffffff0fffffff0fffffff0fffffff0fffffff
-- 033:00000000fffffff0fffffff0fffffff0fffffff0fffffff0fffffff0fffffff0
-- 034:000000000eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee
-- 035:00000000eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0
-- 036:000000000ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0ddddddd
-- 037:00000000ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0
-- 038:000000000ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0ccccccc
-- 039:00000000ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0
-- 040:00000ddd0eefdddd0ddefdde0ddefdef0dddefef0fdddede0efffedd0ddedddd
-- 041:d000dd00eefdddd0edefdddddddefdddddddfde0fdeeeee0eeefddd0dfdefdd0
-- 042:9889998999899889998899899998988899989899888888998899889989999889
-- 043:9998999999988999988888998889988898999988989999989889999899888988
-- 048:0fffffff0fffffff0fffffff0fffffff0fffffff088888880888888800000000
-- 049:fffffff0fffffff0fffffff0fffffff0fffffff0888888808888888000000000
-- 050:0eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0fffffff0fffffff00000000
-- 051:eeeeeee0eeeeeee0eeeeeee0eeeeeee0eeeeeee0fffffff0fffffff000000000
-- 052:0ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0fffffff0fffffff00000000
-- 053:ddddddd0ddddddd0ddddddd0ddddddd0ddddddd0fffffff0fffffff000000000
-- 054:0ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0fffffff0fffffff00000000
-- 055:ccccccc0ccccccc0ccccccc0ccccccc0ccccccc0fffffff0fffffff000000000
-- 056:0ddeffdd0dddefdd0fdeeeff0eeedfdd0ddddfdd0fffffff0fffffff00000000
-- 057:efddefd0efdddfd0efdddee0dffffed0ddeeddd0fffffff0fffffff000000000
-- 058:8999998888888888999899889988998998899989988999889988999899988999
-- 059:9998888988889899999998999999889999888899888989998999888889999988
-- 080:00000000000000000cccccc00cccccc00cccccc00cccccc00cccccc000000000
-- 081:000000000cccccc00cccccc00cccccc00cccccc00cccccc00888888000000000
-- 082:000000000dddddd00dddddd00dddddd00dddddd00dddddd00888888000000000
-- 083:000000000eeeeee00eeeeee00ee44ee00ee44ee00eeeeee00888888000000000
-- 084:000000000ff44ff00ff44ff0044ff440044ff4400ff44ff00883388000000000
-- 088:0000000000999999099998880989998809889999098899990999989909999889
-- 089:0000000099999999888889998888999999999999999999999998888899999888
-- 090:0000000099999900988898809889888099988880998889809888998088899980
-- 092:8888888888888888888888888888888888888888888888888888888888888880
-- 093:8888888888888888888888888888888888888888888888888888888808888888
-- 094:9999999999999999999999999999999999999999999999999999999999999990
-- 095:9999999899999988999998889999888899988888998888889888888808888888
-- 096:0000000002222220022222200222222002222220022222200111111000000000
-- 097:0000000003333330033333300333333003333330033333300111111000000000
-- 098:00000000000000000ffffff00ffffff00ffffff00ffffff00ffffff000000000
-- 099:00000000000000000eeeeee00ee44ee00ee44ee00eeeeee00eeeeee000000000
-- 100:00000000000000000ee44ee00ee44ee0044ee440044ee4400ee44ee000000000
-- 104:0999988909999889099998890989998909889999098899990988999909889999
-- 105:9999999899889988988998889899888899988898998889989888998888888888
-- 106:8888888088888880888898808889988088999880888888908888899088888990
-- 108:8888888088888888888888888888888888888888888888888888888888888888
-- 109:0888888888888888888888888888888888888888888888888888888888888888
-- 110:9999999099999988999998889999888899988888998888889888888888888888
-- 111:0888888888888888888888888888888888888888888888888888888888888888
-- 112:0000000000000000022222200222222002222220022222200222222000000000
-- 113:0000000000000000033333300333333003333330033333300333333000000000
-- 115:000000000eeeeee00ee44ee00ee44ee00eeeeee00eeeeee00888888000000000
-- 116:000000000dd44dd00dd44dd004444440044444400dd44dd00883388000000000
-- 120:0988999809899988099998880999888809988899098889990088888800000000
-- 121:8888888888888898888989988899888889998888888888888888888800000000
-- 122:8889888088998880888988808898888088998880889998808888880000000000
-- 128:0000000006666660066666600666666006666660066666600777777000000000
-- 129:0000000005555550055555500555555005555550055555500777777000000000
-- 131:00000000000000000cccccc00cc44cc00cc44cc00cccccc00cccccc000000000
-- 132:00000000000000000dd44dd00dd44dd004444440044444400dd44dd000000000
-- 134:0000000000dddddd0ddddddd0dd000000dd00eee0dd0e0000dd0e0000dd0e000
-- 135:00000000dddddddddddddddd00000000eeeeeeee000000000000000000000000
-- 136:00000000dddddd00ddddddd000000dd0eee00dd0000e0dd0000e0dd0000e0dd0
-- 140:0888888088888888888998888899998888999988889999888999999899999999
-- 142:0888888089888898889999888899998888999988889999888988889808888880
-- 143:8888888888888888999999999999999999999999999999999999999999999999
-- 144:0000000000000000066666600666666006666660066666600666666000000000
-- 145:0000000000000000055555500555555005555550055555500555555000000000
-- 147:000000000cccccc00cc44cc00cc44cc00cccccc00cccccc00888888000000000
-- 148:000000000cc44cc00cc44cc004444440044444400cc44cc00883388000000000
-- 150:0dd0e0000dd0e0000dd0e0000dd0e0000dd0e0000dd0e0000dd0e0000dd0e000
-- 152:000e0dd0000e0dd0000e0dd0000e0dd0000e0dd0000e0dd0000e0dd0000e0dd0
-- 155:0888888988888899888999998899999988999999888999998888889908888889
-- 156:9999999999999999999999999999999999999999999999999999999999999999
-- 157:9888888099888888999998889999998899999988999998889988888898888880
-- 158:8888888888888888999999999999999999999999999999998888888888888888
-- 159:8899999988999999889999998899999988999999889999998899999988999999
-- 160:0000000007d7d7d00d7d7d7007d7d7d00d7d7d7007d7d7d00ffffff000000000
-- 161:0000000009988990088998800998899008899880099889900ffffff000000000
-- 164:00000000000000000cc44cc00cc44cc004444440044444400cc44cc000000000
-- 166:0dd0e0000dd0e0000dd0e0000dd00eee0dd000000ddddddd00dddddd00000000
-- 167:000000000000000000000000eeeeeeee00000000dddddddddddddddd00000000
-- 168:000e0dd0000e0dd0000e0dd0eee00dd000000dd0ddddddd0dddddd0000000000
-- 169:9988998899889988889988998899889999889988998899888899889988998899
-- 172:8999999889999998889999888899998888999988888998888888888808888880
-- 174:8899998888999988889999888899998888999988889999888899998888999988
-- 175:9999998899999988999999889999998899999988999999889999998899999988
-- 176:0000033300033000003000000300000003000000300000003000000030000000
-- 177:3330000000033000000003000000003000000030000000030000000300000003
-- 178:0000000000000000000003330000300000030000003000000030000000300000
-- 179:0000000000000000333000000003000000003000000003000000030000000300
-- 182:0000000000888888088888880888888908888989088899990888899908889999
-- 183:0000000088888888888888889989989999899899999999999999999999999999
-- 184:0000000088888800888888809888888098988880999988809998888099998880
-- 187:0000888800088888008889990888999988899999889999998899999988999999
-- 188:8888888888888888999999999999999999999999999999998888888888888888
-- 189:8888000088888000999888009999888099999888999999889999998899999988
-- 191:9999999999999999999999999999999999999999999999998888888888888888
-- 192:3000000030000000300000000300000003000000003000000003300000000333
-- 193:0000000300000003000000030000003000000030000003000003300033300000
-- 194:0030000000300000000300000000300000000333000000000000000000000000
-- 195:0000030000000300000030000003000033300000000000000000000000000000
-- 198:0888999908889999088889990888999908889999088889990888999908889999
-- 200:9999888099998880999888809999888099998880999888809999888099998880
-- 203:8899998888999988889999888899998888999988889999888899998888999988
-- 205:8899998888999988889999888899998888999988889999888899998888999988
-- 208:0000000000000000000000000000077700007000000700000007000000070077
-- 209:0000000000000000000000007770000000070000007070000700700070007000
-- 210:0000000000000000000000000000066600006060000606060006606000060606
-- 211:0000000000000000000000006660000060660000060660006060600006066000
-- 212:0000000000000002000000220000022200002222000222220022222200222222
-- 213:0000000020000000220000002220000022220000222220002222220022222200
-- 214:0888999908888999088899990888898908888889088888880088888800000000
-- 215:9999999999999999999999999989989999899899888888888888888800000000
-- 216:9999888099988880999988809898888098888880888888808888880000000000
-- 219:8899999988999999889999998889999908889999008889990008888800008888
-- 220:8888888888888888999999999999999999999999999999998888888888888888
-- 221:9999998899999988999999889999988899998880999888008888800088880000
-- 224:0007070000007000000007770000000000000000000000000000000000000000
-- 225:0000700000070000777000000000000000000000000000000000000000000000
-- 226:0006606000006606000006660000000000000000000000000000000000000000
-- 227:6060600006060000666000000000000000000000000000000000000000000000
-- 228:0000002200000022000000220000002200000022000000220000002200000022
-- 229:2200000022000000220000002200000022000000220000002200000022000000
-- </TILES>

-- <TILES1>
-- 010:000000000000000000000000000000000000000000000000000000000000000f
-- 011:0000000000000000000000000000000000000000000000000fffffffffffffff
-- 012:000000000000000000000ffe0000f00f000ff00f000f000f0000000fff00dddf
-- 013:000000000000000000000000e0000000e0000000e0000000e0000000f0000000
-- 026:000000ff0000eeee0000eeee0000eeee0000eedd0000eede0000eede0000eede
-- 027:ffeeeeeeeeeeeeeeeeeeeeeeeeeeddddddddeeeefeeeeeeeeeeecccceccccccc
-- 028:eeeeeeefeeeeeeefeeeeeddddddddeeeeeeeeeeeeeeeeccccccccccccccccccc
-- 029:fd000000fed00000dddd0000eefd0000efed0000ceed0000ceed0000ceed0000
-- 042:0000eede0000eede0000eede0000eede0000eede0000eede0000eede0000eede
-- 043:ecccccccecccffccecccccfcecccc99cecccc99cecccc99cecccc99ceccccccc
-- 044:cccffcccccfccccccc99cccccc99cccccc99cccccc99cccccccccccccccccccc
-- 045:ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000
-- 058:0000eede0000eede0000eede0000eede00000ede000000df0000000d00000000
-- 059:eccccccceccccccceccccccceccceeeefeeeeeeeeeeeeddddddddfff000eeeff
-- 060:cffcccccccccccccccccceeeeeeeeeeeeeeeeddddddddd00f0000000e0000000
-- 061:ceed0000ceed0000efed0000eefd0000ddd00000000000000000000000000000
-- 074:000000000000000000e0000e0eefffeeeeefffe0eeefff00eeee0000e00e0000
-- 075:00eeaaaaeeeeaaaaeee9aaaa0ed9aaaa0ed9aaaa0e9eeaaa00e9aeee00eeeaaa
-- 076:a0000000ae000000add00000adde0000addee00dee0eddddad00ddddae0000dd
-- 077:00000000000000000cc00000dcccc000ccccc000ccdccc00dceec0000e00e000
-- 090:0000000000000000000000000000000000000000000000000000000800000089
-- 091:00d0e0000ddd0eed00d000000880000008800000888000008990000099900000
-- 092:d0000000dd000000dee00000edd000000dd000000dd000008990000089900000
-- 093:dddddd00d0000d00d0440d00d0440d00d0000d00d0000d000dddd00000000000
-- 106:0000009900000088000000880000008800000088000000000000000000000000
-- 107:8880000088880000899900009999000099990000000000000000000000000000
-- 108:88988888888888888888ffff888ffff008ffff000ffff0000000000000000000
-- 109:0000000080000000000000000000000000000000000000000000000000000000
-- 129:0000000000000000000000000000000000000000000000000000000000000ddd
-- 130:0000000000000000000000000000000000000000000ddd00ddd00d0000000d00
-- 134:0000000000000000000000000000000000000000000000000000000000011130
-- 135:0000000000000000000000000000000000000000000000220000222200222222
-- 136:0000000000000000000000000000000000000000222200002222200022222000
-- 138:000000000000000000000000000000000000000f00000fff0000ffffeeeeeeee
-- 139:00000000000000000000000000000000fffffffffffffffffeeeeeeeeeeeeeee
-- 140:000000ff00000fff0000ff000000f00000000000fff00dddeeeeeeeeeeeeeeee
-- 141:e0000000fe000000fe000000fe000000fe000000ffd00000ffed0000ffeed000
-- 145:00ddd00000d00eed00d0ddd000d0d00000d0d00000d0d00000d0d00d00d0ddde
-- 146:eedd0d00dd0d0d00000d0d00000d0d00000d0d0000dd0d00dde00d00000ddd00
-- 150:0011112301111122111112221111122211122222112222220122222201222222
-- 151:3222222223222222223222222223222223231222221112222122122212112222
-- 152:2222200022222000222220002222200022223000222300002223000022300000
-- 154:eeeeeeeeeeeeeeeeeeeeeeeeeeeeddddeeeedfeeeeeedefeeeeedeefeeeedeee
-- 155:eeeeeeeeeeeeeeeeeeeeddddddddeeeeeeeeeeeeeeeeeeeeeeeedddddddddddd
-- 156:eeeeeeeeeeeeeeddddddddeeeeeeeeeeeeeeeeeeeeeeeedddddddddddddddded
-- 157:eeeeed00dddddd00eeeefd00eeefed00eefeed00ddeeed00ddeeed00ddeeed00
-- 161:00d0000000d00ddd00ddd0000000000000000000000000000000000000000000
-- 162:ddd0000000000000000000000000000000000000000000000000000000000000
-- 165:0000000000000002000000220000002200000222000002220000222200002222
-- 166:2112222122122212221122212211211122211122222222222222222222222222
-- 167:2112222211222222122222232222223022222300222230002223000022300000
-- 168:2300000030000000000000000000000000000000000000000000000000000000
-- 170:eeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeee
-- 171:dddeddddddddeddddddddeddddddddddddddd99dddddd99dddddd99dddddd99d
-- 172:dddddeddddddedddddddddddddd99dddddd99dddddd99dddddd99dddddd99ddd
-- 173:ddeeed00ddeeed00ddeeed00ddeeed00ddeeed00ddeeed00ddeeed00ddeeed00
-- 181:0000222200002222000002220000002200000000000000000000000000000000
-- 182:2222222222222220222220002222000000000000000000000000000000000000
-- 183:2300000000000000000000000000000000000000000000000000000000000000
-- 186:eeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeeeeeeedeef0eeedefe
-- 187:ddddd99dddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeee
-- 188:dddddddddddddedddddeedddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeedd
-- 189:ddeeed00ddeeed00ddeeed00ddeeed00eefeed00eeefed00eeeefd00ddddd000
-- 192:eeeeeee8888888e8888888ee888888ef888888ef888888ef888888efe88888ef
-- 193:8888e8888888e888eeeee888ffffe88effffeeeeffffffe8ffffffe8ffffffe8
-- 194:8e8888888e8888888e888888eeeeeeee88888888888888888888888e8888888e
-- 195:eeeeeeeeeffffffeeffffffeeefffffe8efffffe8efffffeeeeeeeee88888888
-- 202:00eedfee000edddd0000000d0000000d000000ee000ddeee00dddeee0dddddd0
-- 203:eeeeddddddddeeeeeeeeaaaaedeaaaaaedaaaaaaeaeeaaaa0eaaeeee0eeeaaaa
-- 204:dddddd00eeeee000aaadd000aaaade00aaaadeedaaee0eddeeea00ddaaae000d
-- 205:0000000000000000000000000ccc0000dccccc00cccccc00cccccc00dcccc000
-- 208:eeeeeeeeefffffffefffffffefffffffefffffffefffffffefffffffeeeeeeee
-- 209:eeffffe8feffffe8feeeeeeefefffffffefffffffefffffffefffffffeffffff
-- 210:8888888e88888888eee88888ffe88888feeeeeeefefffffffefffffffeffffff
-- 211:88888888e8888888e8888888e8888888eee88888ffe88888ffe88888feeeeeee
-- 218:0dddddd00ddddd000ddddd000888800088888800888008088808808888088888
-- 219:00eeeeee000e00000d0e0000ddd0eeeeddd000000d0000008000000000000000
-- 220:eee000000e0000000ed00000eddd00000ddd000000dee00800eeee80000ee800
-- 221:000000000000000000888800088888808888888008800880880ff088880ff088
-- 224:888e888e888e8888888e8888888e8888888e8888888e888e888e888e888e888e
-- 225:eeeeefff8888efff8888efff8888effe8888effeeeeeeeeefffffffefffffffe
-- 226:fefffffffefffffffeffffffeeeeeeee8888888e8888888e8888888e8888888e
-- 227:fe888888fe888888fee88888ffe88888ffe88888ffe88888ffe88888eeeeee88
-- 234:8808888088008800888008008888800008880000000000000000000000000000
-- 236:0000880000008800000088080000080800000888000000880000000800000000
-- 237:8880088888888888888888888800088880fff08880fff08880fff08088888800
-- 240:eeeeeeee8888888e8888888e8888888e8888888e8888888e8888888e8888888e
-- 241:fffffffefffffffefffffffeffffffeeeeeeeee8888888e8888888e8888888e8
-- 242:8888888e8888888eeeeeeeee88888eff88888eff88888eff88888eff88888eee
-- 243:fffffe88fffffeeefffffe88fffffe88fffffe88fffffe88fffffe88eeeeee88
-- </TILES1>

-- <SPRITES>
-- 112:00000000000000000000000000000000000000000e0000e00e0000e00e0000e0
-- 113:0000000000000000000000000000000000000000000000000e0000e00e0000e0
-- 114:000000000000000000000000000000000000000f0000000e0000000e0000000e
-- 115:00000000000000000000000000000000000000f0000000ef0000000e0000000e
-- 117:00000000000000000000000000000000000000000e0000e00e0000e00e0000e0
-- 118:0000000000000000000000000000000000000000000000000f0000f00e0000e0
-- 128:00000000ddddddddeeeeeeeeecccccceec9cc9ceec9cc9ceecccccceeeeeeeee
-- 129:ddddddddeeeeeeeeecccccceec9cc9ceec9cc9ceecccccceeeeeeeee00000000
-- 130:000000000000dddd0ddddeeeeeeeeeeeeeeeeeeeeeeeeeee0eeeeeee000ddeee
-- 131:0000dddd0ddddeeeeeeeeeeeeeeeeeeeeeeeeeee0eeeeeee000ddeee00000000
-- 133:00000000ddddddddeeeeeeeeeeeeeeeeeeddddeeeeeeeeeeffeeeeff00ffff00
-- 134:ddddddddeeeeeeeeeeeeeeeeeeddddeeeeeeeeeeffeeeeff00ffff0000000000
-- 144:0deaaed0edeaaedeefeddefefde00edf0ee00ee00ee00ee00ff00ff00ff00ff0
-- 145:0eeaaed00feaaede0feddf0e0eeeefe00fe00ee00ff00ff000000ff000000000
-- 146:00edde0000effe0000efff00000ff000000ee000000eef00000fff0000000000
-- 147:00deedef0feddeffffedde0f0ff0d00000efee0f0fe00eef0f0000ff00000000
-- 148:00eeddf000eed0ffffedd0ffff0ef0000eee0ee00fe000ff00ff000000000000
-- 149:0ed88de0e0d88d0eefeddefeff0ee0ff0eeeeee00fe00ef00ff00ff000000000
-- 150:0ed88de00fe88d0e0fedde0e00eee0fe0ee00ef00fe000000ff0000000000000
-- 160:00000000ddddddddeeeeeeeeecccccceefccccfeecfccfceefccccfeeeeeeeee
-- 161:00000000ddddddddeeeeeeedccccccedc9cc9cedc9cc9cedccccccedeeeeeeed
-- 162:000000000ddddddddeeeeeddeccccedde9c9cedde9c9ceddeccccedd0eeeeedd
-- 163:0000000000000ddd0dddddddeedddddeeeeeeeeeeeeeeeee0eeeeeee0000eee0
-- 164:0000000000000ddd0dddddddeedddddceeeeddcceeeedd9c0eeeee9c0000eec0
-- 177:000000000edaade0e0eaae0eefeddefefde00edf0ee00ee00ff00ff00ff00ff0
-- 181:000000000ed88de0e0e88e0eefeddefeff0ee0ff0fe00ef00ff00ff000000000
-- 182:00000000000000000deaaed0edeaaedeefeddefefde00edf0ee00ee00ff00ff0
-- 183:000000000000000000000000000000000deaaed0edeaaedeefeddefefde00edf
-- 192:0000006000600000006000000000000000006000000060000600000006000060
-- 193:0060000000000000000060000000600006000000060000600000006000060000
-- 194:0000600000006000060000000600006000000060000600000006000000000000
-- 195:0600000006000060000000600006000000060000000000000000600006006000
-- 208:0000006000060000000600000000000000006000060060000600000000000060
-- 209:0006000000000000000060000600600006000000000000600000006000600000
-- 210:0000600006006000060000000000006000000060006000000060000000000000
-- 211:0600000000000060000000600060000000600000000000000000600000006000
-- </SPRITES>

-- <SPRITES1>
-- 000:000000000000000000000000000000000000000000000000000000000000000f
-- 001:0000000000000000000000000000000000000000000000000fffffffffffffff
-- 002:000000000000000000000ffe0000f00f000ff00f000f000f0000000fff00dddf
-- 003:000000000000000000000000e0000000e0000000e0000000e0000000f0000000
-- 005:000000000000000000000000000000000000000000000000000000000fffffff
-- 006:00000000000000000000000000000ffe0000f00f000ff00f000f000f0000000f
-- 007:00000000000000000000000000000000e0000000e0000000e0000000e0000000
-- 008:000000000000000000000000000000000000000000000000000000000000000f
-- 009:0000000000000000000000000000000000000000000000000fffffffffffffff
-- 010:000000000000000000000ffe0000f00f000ff00f000f000f0000000fff00dddf
-- 011:000000000000000000000000e0000000e0000000e0000000e0000000f0000000
-- 016:000000ff0000eeee0000eeee0000eeee0000eedd0000eede0000eede0000eede
-- 017:ffeeeeeeeeeeeeeeeeeeeeeeeeeeddddddddeeeefeeeeeeeeeeecccceccccccc
-- 018:eeeeeeefeeeeeeefeeeeeddddddddeeeeeeeeeeeeeeeeccccccccccccccccccc
-- 019:fd000000fed00000dddd0000eefd0000efed0000ceed0000ceed0000ceed0000
-- 020:0000000f000000ff0000eeee0000eeee0000eeee0000eedd0000eede0000eede
-- 021:ffffffffffeeeeeeeeeeeeeeeeeeeeeeeeeeddddddddeeeefeeeeeeeeeeecccc
-- 022:ff00dddfeeeeeeefeeeeeeefeeeeeddddddddeeeeeeeeeeeeeeeeccccccccccc
-- 023:f0000000fd000000fed00000dddd0000eefd0000efed0000ceed0000ceed0000
-- 024:000000ff0000eeee0000eeee0000eeee0000eedd0000eede0000eede0000eede
-- 025:ffeeeeeeeeeeeeeeeeeeeeeeeeeeddddddddeeeefeeeeeeeeeeecccceccccccc
-- 026:eeeeeeefeeeeeeefeeeeeddddddddeeeeeeeeeeeeeeeeccccccccccccccccccc
-- 027:fd000000fed00000dddd0000eefd0000efed0000ceed0000ceed0000ceed0000
-- 032:0000eede0000eede0000eede0000eede0000eede0000eede0000eede0000eede
-- 033:ecccccccecccffccecccccfcecccc99cecccc99cecccc99cecccc99ceccccccc
-- 034:cccffcccccfccccccc99cccccc99cccccc99cccccc99cccccccccccccccccccc
-- 035:ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000
-- 036:0000eede0000eede0000eede0000eede0000eede0000eede0000eede0000eede
-- 037:ecccccccecccccccecccffccecccccfcecccc99cecccc99cecccc99cecccc99c
-- 038:cccccccccccffcccccfccccccc99cccccc99cccccc99cccccc99cccccccccccc
-- 039:ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000
-- 040:0000eede0000eede0000eede0000eede0000eede0000eede0000eede0000eede
-- 041:ecccccccecccffccecccccfcecccc99cecccc99cecccc99cecccc99ceccccccc
-- 042:cccffcccccfccccccc99cccccc99cccccc99cccccc99cccccccccccccccccccc
-- 043:ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000
-- 048:0000eede0000eede0000eede0000eede00000ede000000df0000000d00000000
-- 049:eccccccceccccccceccccccceccceeeefeeeeeeeeeeeeddddddddfff000eeeff
-- 050:cffcccccccccccccccccceeeeeeeeeeeeeeeeddddddddd00f0000000e0000000
-- 051:ceed0000ceed0000efed0000eefd0000ddd00000000000000000000000000000
-- 052:0000eede0000eede0000eede0000eede0000eede00000ede000000df0000000d
-- 053:eccccccceccccccceccccccceccccccceccceeeefeeeeeeeeeeeeddddddddfff
-- 054:cccccccccffcccccccccccccccccceeeeeeeeeeeeeeeeddddddddd00f0000000
-- 055:ceed0000ceed0000ceed0000efed0000eefd0000ddd000000000000000000000
-- 056:0000eede0000eede0000eede0000eede00000ede000000df0000000d00000000
-- 057:eccccccceccccccceccccccceccceeeefeeeeeeeeeeeeddddddddfff000eeeff
-- 058:cffcccccccccccccccccceeeeeeeeeeeeeeeeddddddddd00f0000000e0000000
-- 059:ceed0000ceed0000efed0000eefd0000ddd00000000000000000000000000000
-- 064:000000000000000000e0000e0eefffeeeeefffe0eeefff00eeee0000e00e0000
-- 065:00eeaaaaeeeeaaaaeee9aaaa0ed9aaaa0ed9aaaa0e9eeaaa00e9aeee00eeeaaa
-- 066:a0000000ae000000adde0000addee00daddeddddee00ddddad0000ddae000000
-- 067:000000000cc00000dcccc000ccccc000ccdccc00dceec0000e00e000dddddd00
-- 068:00000000000000000000000e000000ee00000eee0000fee00000fff0000efff0
-- 069:000eeeffeeeeaaaaeeeeaaaaeee9aaaa0ed9aaaa0ed9aaaa009eeaaa00e9aeee
-- 070:e0000000a0000000ae000000adde0000addee00daddeddddee00ddddad0000dd
-- 071:00000000000000000cc00000dcccc000ccccc000ccdccc00dceec0000e00e000
-- 072:0000000000000000000000000000000e0000000e0000000e0000000f0000000f
-- 073:00eeaaaaeeeeaaaaeee9aaaaeed9aaaae0d9aaaae09eeaaafce9aeeeccccccaa
-- 074:a0000000ae000000add00000adde0000addee00dee0eddddad00ddddae0000dd
-- 075:00000000000000000cc00000dcccc000ccccc000ccdccc00dceec0000e00e000
-- 080:0000000000000000000000000000000000000000000000000000000800000089
-- 081:00d0e0000ddd0eed00d000000880000008800000888000008990000099900000
-- 082:d0000000dd000000dee00000edd0000009900000099000008990000089900000
-- 083:d0000d00d0440d00d0440d00d0000d00d0000d000dddd0000000000000000000
-- 084:000eeee0000ee000000ee0000000000000000000000000000000000800000089
-- 085:00eeeaaa0ed0e0000ed00eed0880000008800000888000008990000099900000
-- 086:ae000000d0000000dd000000edd000000dd00000099000000990000009900000
-- 087:dddddd00d0000d00d0440d00d0440d00d0000d00d0000d000dddd00000000000
-- 088:0000000000000000000000000000000000000000000000000000000000000008
-- 089:ccccc000ccccceee0cce000e0008000e0888000088888008888fff0888ffff98
-- 090:d000000000000000e0000000e00000009e000000990000008800000088000000
-- 091:dddddd00d0000d00d0440d00d0440d00d0000d00d0000d000dddd00000000000
-- 096:0000009900000088000000880000008800000088000000000000000000000000
-- 097:8880000088880000899900009999000099990000000000000000000000000000
-- 098:88988888888888888888ffff888ffff008ffff000ffff0000000000000000000
-- 099:0000000080000000000000000000000000000000000000000000000000000000
-- 100:0000009900000088000000880000000800000000000000000000000000000000
-- 101:8880000088880000888800008880000000000000000000000000000000000000
-- 102:0999000009999990088999990888998808889888088888880008888800000000
-- 103:0000000000000000900000008900000088000000880000008800000000000000
-- 104:00000008000000080000000f0000000000000000000000000000000000000000
-- 105:8fffff99fffff088ffff00880000008800000088000000080000000000000000
-- 106:9900000099900000899000008888000088880000888800000000000000000000
-- 113:000000000000000000000000000000000000000000000000000000000fffffff
-- 114:00000000000000000000000000000ffe0000f00f000ff00f000f000f0000000f
-- 115:00000000000000000000000000000000e0000000e0000000e0000000e0000000
-- 116:000000000000000000000000000000000000000000000000000000000000000f
-- 117:0000000000000000000000000000000000000000000000000fffffffffffffff
-- 118:000000000000000000000ffe0000f00f000ff00f000f000f0000000fff00dddf
-- 119:000000000000000000000000e0000000e0000000e0000000e0000000f0000000
-- 128:0000000f000000ff0000eeee0000eeee0000eeee0000eedd0000eede0000eede
-- 129:ffffffffffeeeeeeeeeeeeeeeeeeeeeeeeeeddddddddeeeefeeeeeeeeeeecccc
-- 130:ff00dddfeeeeeeefeeeeeeefeeeeeddddddddeeeeeeeeeeeeeeeeccccccccccc
-- 131:f0000000fd000000fed00000dddd0000eefd0000efed0000ceed0000ceed0000
-- 132:000000ff0000eeee0000eeee0000eeee0000eedd0000eede0000eede0000eede
-- 133:ffeeeeeeeeeeeeeeeeeeeeeeeeeeddddddddeeeefeeeeeeeeeeecccceccccccc
-- 134:eeeeeeefeeeeeeefeeeeeddddddddeeeeeeeeeeeeeeeeccccccccccccccccccc
-- 135:fd000000fed00000dddd0000eefd0000efed0000ceed0000ceed0000ceed0000
-- 144:0000eede0000eede0000eede0000eede0000eede0000eede0000eede0000eede
-- 145:ecccccccecccccccecccffccecccccfcecccc99cecccc99cecccc99cecccc99c
-- 146:cccccccccccffcccccfccccccc99cccccc99cccccc99cccccc99cccccccccccc
-- 147:ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000
-- 148:0000eede0000eede0000eede0000eede0000eede0000eede0000eede0000eede
-- 149:ecccccccecccffccecccccfcecccc99cecccc99cecccc99cecccc99ceccccccc
-- 150:cccffcccccfccccccc99cccccc99cccccc99cccccc99cccccccccccccccccccc
-- 151:ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000ceed0000
-- 160:0000eede0000eede0000eede0000eede0000eede00000ede000000df0000000d
-- 161:eccccccceccccccceccccccceccccccceccceeeefeeeeeeeeeeeeddddddddfff
-- 162:cccccccccffcccccccccccccccccceeeeeeeeeeeeeeeeddddddddd00f0000000
-- 163:ceed0000ceed0000ceed0000efed0000eefd0000ddd000000000000000000000
-- 164:0000eede0000eede0000eede0000eede00000ede000000df0000000d00000000
-- 165:eccccccceccccccceccccccceccceeeefeeeeeeeeeeeeddddddddfff000eeeff
-- 166:cffcccccccccccccccccceeeeeeeeeeeeeeeeddddddddd00f0000000e0000000
-- 167:ceed0000ceed0000efed0000eefd0000ddd00000000000000000000000000000
-- 176:000000000000000000000000000000000000000e0000000e0000000e0000000e
-- 177:00eeaaaaeeeeaaaaeee9aaaaee09aaaaee08aaaaee08eaaae000aeeee00d000d
-- 178:a0000000ae000000add00000adde0000addee00dee0eddddad00ddddae0000dd
-- 179:00000000000000000cc00000dcccc000ccccc000ccdccc00dceec0000e00e000
-- 180:0000000000000000000000000000000e000000ee0000fee0000efe0000eeff00
-- 181:00eeaaaaeeeeaaaaeee9aaaae009aaaa0008aaaa0008eaaa0000aeee000d000d
-- 182:a0000000ae000000add00000adde0000addee00dee0eddddad00ddddae0000dd
-- 183:00000000000000000cc00000dcccc000ccccc000ccdccc00dceec0000e00e000
-- 192:000000de00000ddd00000ddd00000ddd00000ddd000000dd0000000000000000
-- 193:e0ddd0ddc00de00ecc0ee00ec00ee00ec00ee0eec00880080008800800099998
-- 194:d000000000000000e0000000e000000000000000000000000000000000000000
-- 195:dddddd00d0000d00d0440d00d0440d00d0000d00d0000d000dddd00000000000
-- 196:00eeee0000eeee0000ee0e000000000000000000000000000000000000000000
-- 197:00ddd0dd000de00e000ee00e000ee00e00ee000e00ee00090899000988990008
-- 198:d000000000000000e0000000e000000090000000900000009000000080000000
-- 199:dddddd00d0000d00d0440d00d0440d00d0000d00d0000d000dddd00000000000
-- 209:0008999900889999008888890088888800888888000888880000000000000000
-- 210:0000000080000000800000008800000088000000000000000000000000000000
-- 212:0000000000000008000000080000000800000000000000000000000000000000
-- 213:8899000988899009888990888888908888888888888888880000008800000000
-- 214:9900000099900000999000008999000088990000889900008888000000000000
-- </SPRITES1>

-- <MAP>
-- 001:00000000000000000000000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c900c9c9c9c9c9c9c9c9c9c9c9c9c90000c59797979797979797979797979797979797d500c9c9c9c9c9c9c9c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 002:00000000000000000000000000000000000000000000000000000000000000c90000000000000000000008c900c9c9c90000000000000000c9c90000a69a000000c99ac90000000000000000009a8600c9000000000a1ac90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 003:00000000000000000000000000000000000000000000000000000000000000c9000025251a1a1a1a1a1a1ac900c9c9000000000a0000000000c90000a600000000000000000000000000000000008600c9002525250025c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 004:00000000000000000000000000000000000000000000000000000000000000c90a25250000000000000000c900c900000000001a0825250000c90000a600000045454545450000000000000000008600c9002500250025c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 005:00000000000000000000000000000000000000000000000000000000000000c90000000000000000000000c900c90000000000250000250000c90000a6000000458595a5450000000000000000008600c9002525352525c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 006:00000000000000000000000000000000000000000000000000000000000000c90000000000000000000000c900c90000000000250000250000c90000a60a2525458696a6451a251a1a1a1a1a1a188600c9002525352525c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 007:00000000000000000000000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c900c90000252525352525250000c90000a6000000358797a7350000000000000000008600c9002500250025c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 008:000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000c90000250000250000000000c90000a600000035353535350000000000000000008600c9002525250025c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 009:00000000000000000000000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c900c90000250000250000000000c90000a600000000000000000000000000000000008600c900000000001ac90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 010:00000000000000000000000000000000000000000000000000000000000000c90000000000000000000008c900c900002525252500000000c9c90000a69a000000c99ac90000000000000000009a8600c900000000001ac90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 011:00000000000000000000000000000000000000000000000000000000000000c90000000000451a35251a1ac900c9c90000000000000000c9c9c90000c69595959595959595959597979797979795d600c9081a1a1a1a1ac90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 012:00000000000000000000000000000000000000000000000000000000000000c90000000000450000000000c900c9c9c9c9c9c9c9c9c9c9c9c9c900000000000000000000000000000000000000000000c9000000000000c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 013:00000000000000000000000000000000000000000000000000000000000000c90000000000450000000000c900000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c900c9c9c9c9c9c9c9c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 014:00000000000000000000000000000000000000000000000000000000000000c91a1a3535351a0000000000c900c9c9c9c9c9c9c9c9c9c9c9c9c90000c90025252500252525002525250000000000c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 015:00000000000000000000000000000000000000000000000000000000000000c90a00000000000000000000c900c9c9000000000000000000c9c90000c90025002500250025002500250000000000c900c9c9c9c9c9c9c9c9c9c9c9c9c9c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 016:00000000000000000000000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c900c900000000000a0000000000c90000c90a252535253525352535253525351a1a08c900c9000000000000000000000000c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 017:000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000c90000252525352525250000c90000c90000002500250025002500250025000000c900c9000025252525252525000800c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 018:00000000000000000000000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c900c90000250000250000250000c90000c90000002525250025252500252525000000c900c9000025252525000025001a00c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 019:00000000000000000000000000000000000000000000000000000000000000c90a2525252500000000c9c9c900c90000250000250000250000c90000c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c900c9000000000025252525001a00c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 020:00000000000000000000000000000000000000000000000000000000000000c900000000250000000000c9c900c90000353535453535350000c900000000000000000000000000000000000000000000c90a1a25252535353525001a00c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 021:00000000000000000000000000000000000000000000000000000000000000c92525252535252525000000c900c90000250000250000250000c900000000000000000000000000000000000000000000c9000000000025252525251a00c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 022:00000000000000000000000000000000000000000000000000000000000000c92500000025000025000000c900c90000250000250000250000c900000000000000000000000000000000000000000000c9000000000025250000000000c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 023:00000000000000000000000000000000000000000000000000000000000000c92525252535252535252500c900c90000252525352525250000c900000000000000000000000000000000000000000000c9000000000025250000000000c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 024:00000000000000000000000000000000000000000000000000000000000000c90000000025000025002500c900c90000000000080000000000c900000000000000000000000000000000000000000000c9000000000000000000000000c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 025:00000000000000000000000000000000000000000000000000000000000000c900c9000025252535253525c900c9c9c9c9c9c9c9c9c9c9c9c9c900000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c9c90000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 026:00000000000000000000000000000000000000000000000000000000000000c900c9c90000000025002525c900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 027:00000000000000000000000000000000000000000000000000000000000000c900c9c9c900000025252525c900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 028:00000000000000000000000000000000000000000000000000000000000000c90000c9c9c9000000000025c900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 029:00000000000000000000000000000000000000000000000000000000000000c90000000000000000000008c900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 030:00000000000000000000000000000000000000000000000000000000000000c9c9c9c9c9c9c9c9c9c9c9c9c900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- </MAP>

-- <WAVES>
-- 000:00000000ffffffff00000000ffffffff
-- 001:0123456789abcdeffedcba9876543210
-- 002:0123456789abcdef0123456789abcdef
-- 004:00000000000fffff00000000000fffff
-- </WAVES>

-- <SFX>
-- 000:000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000307000000000
-- 001:0000000000000000000000000000100010001000100020002000300040004000500060007000700080009000a000b000c000d000e000e000f000f000300000000000
-- 002:000000000000000000000000000000001000100020003000400050006000700090009000a000b000c000d000d000d000d000d000e000e000f000f000310000000000
-- 003:000000000000000000000000000000001000100020003000400050006000700090009000a000b000c000d000d000d000d000d000e000e000f000f000320000000000
-- 004:000010001000100020002000300030004000500060006000700070008000800080009000900090009000a000a000a000a000a000a000a000a000a000400000000000
-- 008:040004000400040004000400040004000400040004000400040004000400040004000400040004000400040004000400040004000400040004000400400000000000
-- 009:04000400040004000400040004001400140024002400340044005400640074009400a400a400b400b400c400c400d400d400d400e400e400f400f400400000000000
-- 010:04000400040004000400040004001400140024002400340044005400640074009400a400a400b400b400c400c400d400d400d400e400e400f400f400412000000000
-- 011:04000400040004000400040004001400140024002400340044005400640074009400a400a400b400b400c400c400d400d400d400e400e400f400f400420000000000
-- 012:04000400040004000400040004001400140024002400340044005400640074009400a400a400b400b400c400c400c400d400d400d400d400d400d400400000000000
-- 016:010001000100010001000100010001000100010001000100010001000100010001000100010001000100010001000100010001000100010001000100400000000000
-- 017:0100010001001100110011002100210031004100510061006100810091009100a100a100b100c100d100d100e100f100f100f100f100f100f100f100300000000000
-- 018:0100010001001100110011002100210031004100510061006100810091009100a100a100b100c100d100d100e100f100f100f100f100f100f100f100410000000000
-- 019:0100010011001100110011001100210021002100310031004100410051005100510051006100610071008100810091009100a100a100b100b100b100300000000000
-- 020:020002000200020002000200020002000200020002000200020002000200020002000200020002000200020002000200020002000200020002000200400000000000
-- 021:020012001200120022002200220032003200320042004200420052005200620072007200820082009200a200b200c200d200e200e200f200f200f200400000000000
-- 022:0200020002000200120012000200120012001200220022003200420042005200520062007200720082009200a200b200c200c200d200d200e200f200410000000000
-- 023:0200020012001200120022002200320042004200520062006200720072008200820092009200a200a200b200b200b200a200a2009200920092009200410000000000
-- 024:00001000100010002010201020102020302030102020303030404040504050506050706080709080a080a080b090b0a0c0b0d0b0e0c0f0d0f0e0f0e0295000000000
-- 025:00001000100010002010201020102020302030102020303030404040504050506050706080709080a080a080b090b0a0c0b0d0b0e0c0f0d0f0e0f0e02a5000000000
-- 026:00001000100010002010201020102020302030102020303030404040504050506050706080709080a080a080b090b0a0c0b0d0b0e0c0f0d0f0e0f0e02b5000000000
-- 028:0300030013001300130013001300230013002300230023003300430053004300730083009300a300a300b300c300c300e300e300f300f300f300f300400000000000
-- 029:0300030013001300130013001300230013002300230023003300430053004300730083009300a300a300b300c300c300e300e300f300f300f300f300410000000000
-- 030:0300030013001300130013001300230013002300230023003300430053004300730083009300a300a300b300c300c300e300e300f300f300f300f300420000000000
-- 031:0300030013001300130013001300230013002300230023003300430053004300730083009300a300a300b300c300c300e300e300f300f300f300f300430000000000
-- 034:23f033d043c063908370a360c350d340e330f3309320b300c300d300e300f300b300c300d300e300f300d300e300f300f300f300f300f300f300f300470000000000
-- 035:9f508f407f408f408f50af70af70bf80bf90bf90af90afa09fa09f909f803f403f404f506f809f909fa09fa09fa06fa04fa03fa03fa03fa03fa05fa06600000f0f00
-- 048:10003010403050306040705080608050a040b050c050e050f050f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000300000000000
-- 049:030023003330434053507370739093a0b3d0d3f0e300f300f300f300f300f300f300f300f300f300f300f300f300f300f300f300f300f300f300f300310000000000
-- 050:2200220042007200920092008200320012002200820082007200320032007200420032001200120032006200820082007200520032003200820082002100000f0000
-- 051:30f070c09090c060e030f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000200000000000
-- 052:f020f020e020e000e000e000d040d040c040c000b000b000b040a04090408000800070006040604050404000300030002040104010400000000000005000005fcd00
-- 053:1020102020202000200030003040404040404060506060606040704070408020802090209020a020a040b000b000b000c040c040d040d000e000e000580000e06d00
-- 054:1020102020202000200030003040404040404020502060206040704070408060806090609020a020a040b000b000b000c040c040d040d000e000e000500000e06d00
-- 055:3010502060308040a060c070e070f060f020f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000f000380000000000
-- </SFX>

-- <PATTERNS>
-- 000:e472570a4100e47057000000000000000000e47057000000c00057000000c00057000000000000000000c00057000000500059000000500059000000000000000000400059000000e00057000000e00057000000900057000000000000000000e00057000000e00057000000000000000000e00057000000c00057000000c00057000000000000000000c00057000000a00057000000a00057000000c00057000000c00057000000e00057000000e00057000000000000000000900057000000
-- 001:e3364604a100000000000000000000000000400048000000c00046000000000000000000000000000000c00046000000500048000000000000000000000000000000700048000000500048000000e00046000000900046000000c00046000000e00046000000000000000000000000000000400048000000c00046000000000000000000000000000000c00046000000a00046000000000000000000c00046000000000000000000e00046000000000000000000000000000000000000000000
-- 002:e00035000000000000000000400037000000000000000000500037000000000000000000400037000000000000000000500037000000000000000000700037000000000000000000900037000000700037000000500037000000400037000000e00035000000000000000000400037000000000000000000500037000000000000000000400037000000000000000000700037000000000000000000500037000000000000000000e00035000000000000000000900037000000000000000000
-- 003:4881eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb0000004000eb0000004000eb0000004000d30000004000eb000000
-- 004:9a41a60000007000a60000006000a6000000e000a40000009000a60000007000a60000006000a6000000e000a40000007000a60000005000a60000004000a6000000c000a40000007000a60000005000a60000004000a6000000c000a40000005000a60000004000a6000000e000a4000000a000a40000005000a60000004000a6000000e000a4000000a000a4000000c000a40000009000a4000000c000a40000009000a4000000d000a40000009000a4000000d000a40000004000a6000000
-- 005:ecc1c40000000000000000000000000000000000000000009000c4000000000000000000000000000000000000000000e000c4000000000000000000000000000000000000000000000000000000000000000000c000c40000000000000000005000c6000000000000000000000000000000000000000000c000c40000000000000000000000000000000000000000005000c60000000000000000000000000000000000000000000000000000000000000000005000c6000000000000000000
-- 006:e00015000000000000000000900015000000000000000000e00015000000000000000000900015000000000000000000e00015000000000000000000900015000000000000000000e00015000000000000000000c00015000000000000000000500017000000000000000000c00015000000000000000000500017000000000000000000c00015000000000000000000500017000000000000000000c00015000000000000000000500017000000000000000000c00015000000000000000000
-- 007:7000c6000000000000000000000000000000000000000000e000c4000000000000000000000000000000000000000000b000c60000000000000000007000c60000000000000000000000000000000000000000004000c60000000000000000009000c60000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000991000000000881000000000771000000000661000000000551000000000441000000000221000000001000000ff100
-- 008:700015000000000000000000b00015000000000000000000700015000000000000000000b00015000000000000000000700015000000000000000000b00015000000000000000000b00017000000000000000000700017000000000000000000500017000000000000000000900015000000000000000000400017000000000000000000900015000000000000000000500017000000000000000000900015000000000000000000400017000000000000000000900015000000000000000000
-- 009:acc146000000000000000000000000000000000000000000c00046000000000000000000000000000000000000000000a00046000000000000000000000000000000000000000000000000000000000000000000700046000000000000000000900026000000000000000000000000000000000000000000e00046000000000000000000000000000000000000000000500048000000000000000000000000000000000000000000000000000000000000000000e00046000000000000000000
-- 010:e00015000000000000000000a00015000000000000000000e00015000000000000000000a00015000000000000000000e00015000000000000000000a00015000000000000000000500017000000000000000000400017000000000000000000e00015000000000000000000900015000000000000000000e00015000000000000000000900015000000000000000000e00015000000000000000000900015000000000000000000500017000000000000000000400017000000000000000000
-- 011:4aa148000000000000000000000000000000000000000000500048000000000000000000000000000000000000000000400048000000000000000000000000000000000000000000000000000000000000000000b000260000000000000000004000480000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000881000000000771000070000661000000000551000000009441c6000000d331c60000004221c80000009111c8000000
-- 012:d00017000000000000000000900017000000000000000000e00017000000000000000000900017000000000000000000400019000000000000000000900017000000000000000000500019000000000000000000900017000000000000000000400019000000000000000000900017000000000000000000e00017000000000000000000900017000000000000000000d00017000000000000000000900017000000000000000000400017000000000000000000900017000000000000000000
-- 013:700077000000000000000000000000000000000000000000000000000000000000000000400077000000000000000000900077000000000000000000700077000000000000000000400077000000000000000000e00075000000000000000000400077000000000000000000000000000000000000000000d00075000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000400077000000000000000000
-- 014:988126000000d00026000000400028000000900028000000900026000000d00026000000400028000000900028000000900026000000d00026000000400028000000700028000000900026000000d00026000000400028000000700028000000900026000000d00026000000400028000000500028000000900026000000d00026000000400028000000500028000000900026000000d00026000000f00026000000400028000000900026000000d00026000000f00026000000400028000000
-- 015:4881fb0000000000000000004000fb0000000000004000fb4000fb0000000000000000004000eb0000000000000000004881fb0000000000000000004000fb0000000000004000fb4000fb0000004000fb0000004000eb0000000000000000004881fb0000000000000000004000fb0000000000004000fb4000fb0000000000000000004000eb0000000000000000004881fb0000000000000000004000fb0000000000004000fb4000fb0000004000fb0000004000eb000000000000000000
-- 016:500077000000000000000000500077000000000000000000000000000000000000000000e00075000000000000000000500077000000000000000000b00077000000000000000000900077000000000000000000700077000000000000000000900077000000000000000000900077000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 018:e00046000000000000000000000000000000000000000000000000000000000000000000e00046000000000000000000c00046000000000000000000a00046000000000000000000900046000000000000000000700046000000000000000000900046000000000000000000000000000000700046000000600046000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e00046000000000000000000000000000000000000000000
-- 019:c00046000000000000000000000000000000000000000000000000000000000000000000900046000000000000000000d000460000000000000000000000000000000000000000000000000000000000000000009000460000000000000000004000480000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000aa100000000088100000000066100000000044100000000022100000000000000000000011100000000000000000000
-- 020:400027000000700027000000a00027000000500029000000400027000000700027000000a00027000000500029000000400027000000700027000000900027000000e00027000000400027000000700027000000a00027000000e00027000000e00025000000900027000000c00027000000e00027000000e00025000000900027000000c00027000000e00027000000e00025000000900027000000c00027000000600029000000e00025000000900027000000c00027000000600029000000
-- 021:400027000000600027000000c00027000000400029000000400027000000600027000000c00027000000400029000000400027000000900027000000b00027000000d00027000000400027000000900027000000b00027000000d00027000000d00025000000400027000000900027000000d00027000000900027000000d00027000000400029000000900029000000900027000000d00027000000400029000000900029000000900027000000d00027000000400029000000b00029000000
-- 022:9a41a60000007000a60000006000a6000000e000a40000009000a60000007000a60000006000a6000000e000a40000007000a6000000b000a6000000e000a60000007000a8000000b000a80000007000a8000000e000a6000000b000a60000009000a60000006000a60000009000a6000000b000a6000000c000a6000000b000a6000000c000a6000000e000a60000004000a8000000e000a60000004000a80000006000a80000009000a8000000b000a8000000c000a8000000e000a8000000
-- 023:4881d90000000000000000004000e90000004000f90000004000d90000000000000000004000d90000000000000000004000e90000004000f90000004000d90000000000000000004000d90000000000000000004000e90000004000f90000004000d90000000000000000004000d90000000000000000004000e90000004000f90000004000d90000000000000000004000d90000000000000000004000e90000004000f90000004000d90000000000000000004000d9000000000000000000
-- 024:e3364604a100000000000000000000000000000000000000000000000000000000000000000000000000000000000000400048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000500048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000700048000000000000000000000000000000000000000000900048000000000000000000000000000000000000000000
-- 025:4881f90000004880f90000004000e90000004000f90000004000d90000000000000000004000d90000000000000000004880f90000004880f90000004000e90000004000f90000004000d90000000000000000004000d90000000000000000004881f90000004881f90000004000e90000004000f90000004000d90000004880f90000004880f90000004000e90000004000f90000004000f90000004000f90000004000f90000004000f90000004000f90000004000f94000f94000f94000f9
-- 026:93364804a100002400000000000000000000000000000000000000000000000000000000000000000000000000000000b00048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000c00048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000d0004800000000000000000000000000000000000000000040004a000000000000000000000000000000000000000000
-- </PATTERNS>

-- <PATTERNS1>
-- 000:4e4146000000800046000000b00046000000f00046000000000000000000000000000000000000000000000000000000faa136000000f66136000000f33136000000f11136000000f66136000000f33136000000f11136000000f111360000004e4146000000800046000000b00046000000600048000000000000000000000000000000000000000000000000000000888136000000b77136000000f66136000000655138000000877136000000b55136000000f33136000000611138000000
-- 001:4ff1a30000000000000000000aa1000000000000000000004aa0c10000000000000000000000000000000000000000004991f90000004771f90000004551f90000004331d90000004221f90000004221f90000004111f90000004111f90000004ff1a30000000000000000000aa1000000000000000000004aa0c10000000000000000000000000000000000000000004991f90000004771f90000004551f90000004331d90000004221f90000004221f90000004111f90000004111f9000000
-- 002:04a100002400000000000000000000000000000000000000f42677000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000600079000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 003:800015000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000600015000000800015000000600015000000800015000000b00015000000a00015000000600015000000800015000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000600015000000800015000000600015000000800015000000b00015000000d00015000000f00015000000600017000000
-- 004:fe4146000000600048000000a00048000000d00048000000000000000000000000000000000000000000000000000000daa138000000d66138000000d33138000000d11138000000d88138000000d66138000000d44138000000d22138000000cf4148000000d00048000000800048000000600048000000000000000000000000000000000000000000000000000000caa138000000c66138000000c33138000000c11138000000c88138000000c66138000000c44138000000c22138000000
-- 005:04e10000000000000000000000000000000000000000000082727900000000000000000008a10000000000000000000004810000000000000000000002410000000000000000000001210000000000000000000001110000000000000000000010000000000000000000000004e10000000000000000000062927900000000000000000008a100000000000000000000048100000000000000000000024100000000000000000000012100000000000000000000011100000000000000000000
-- 006:d00015000000000000000000000000000000000000000000100000000000000000000000000000000000700015000000d00015000000d00015000000000000000000000000000000f00035000000000000000000d00015000000000000000000c00015000000d00015000000500017000000f00035000000000000000000000000000000000000000000000000000000f00015000000d00015000000c00015000000d00015000000c00015000000800015000000a00015000000600015000000
-- 007:0000000000000000000000000000000000000000000000004991c30000000000000000000000000000000000000000004991f90000004771f90000004551f90000004331d90000004771f90000004551f90000004441f90000004221d90000000000000000000000000000000000000000000000000000004991c30000000000000000000000000000000000000000004991f90000004771f90000004551f90000004331d90000004771f90000004551f90000004441f94020f94220f94220f9
-- 008:ae4148000000000000000000d00048000000000000000000a00048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000f00046000000000000000000000000000000600048000000800048000000f00048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 009:f3727704a100000000000000000000000000000000000000000000000000000000000000000000000000000000000000629279000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000847279000000000000000000800079000000000000000000a37279000000000000000000847279000000000000000000000000000000000000000000600079000000000000000000000000000000000000000000
-- 010:ff41a60000006000a6000000a000a6000000d000a6000000f000a60000006000a6000000a000a6000000d000a6000000f000a60000006000a6000000a000a6000000d000a60000005000a80000006000a80000005000a8000000d000a6000000f000a60000006000a6000000a000a6000000d000a6000000f000a60000006000a6000000a000a6000000d000a6000000f000a60000006000a6000000a000a6000000d000a60000005000a80000006000a80000005000a8000000d000a6000000
-- 011:f4f175041600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000500077000000000000000000000000000000000000000000600077000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000800077000000000000000000000000000000000000000000
-- 012:a4e177041600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000d00077000000000000000000000000000000000000000000c00077000000000000000000000000000000000000000000000000000000000000000000d00077000000000000000000f00077000000000000000000000000000000d00077000000c00077000000000000000000000000000000000000000000
-- 013:faa192000000000000000000f00090000000000000000000f00090000000000000000000f00090000000000000000000f00090000000000000000000f00090000000000000000000f00090000000600092000000a00092000000d00092000000f00092000000000000000000f00090000000000000000000f00090000000000000000000f00090000000000000000000f00092000000d00092000000a00092000000d00092000000c00092000000800092000000a00092000000600092000000
-- 014:f3a275000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e00075000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 015:f000a60000006000a6000000a000a6000000d000a6000000f000a60000006000a6000000a000a6000000d000a6000000f000a60000006000a6000000a000a6000000d000a6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 016:f38275000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e38275000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e46275000000000000000000000000000000000000000000e38275000000000000000000000000000000000000000000
-- 017:f3827504f100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e38275000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 018:ff41a60000006000a6000000a000a6000000d000a6000000fd41a60000006000a6000000a000a6000000d000a6000000fb41a60000006000a6000000a000a6000000d000a6000000f931a60000006000a6000000a000a6000000d000a6000000f731a60000006000a6000000a000a6000000d000a6000000f531a60000006000a6000000a000a6000000d000a6000000f321a60000006000a6000000a000a6000000d000a6000000f111a60000006000a6000000a000a6000000d000a6000000
-- 019:af41c60024000000000000000000000000000000000000000000000000000000000000008000c60000000000000000006000c60000000000000000000000000000000000000000008000c6000000000000000000000000000000000000000000a000c6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a000c4000000d000c4000000f000c40000004000c6f000c4d000c4000000f000c4000000d000c4000000
-- 020:0ff100000000a02415000000a00017000000800017600017800017600017f00015000000600017000000800017000000000000000000800017000000000000000000800017000000000000000000800017000000600017000000800017000000500017000000000000000000000000000000000000000000000000000000000000000000f00015000000e00015000000000000000000a00035000000000000000000a00037000000000000000000000000000000000000000000000000000000
-- 021:4881950000000000000000004000950000000000000000004000930000000000000000004000950000000000000000004aa1950000000000000000004000950000000000000000004000930000000000000000004000950000000000000000004aa1950000000000000000004000950000000000000000004000930000000000000000004000950000000000000000004aa1950000000000000000004000950000000000000000004000930000000000000000004000f94000f94000f94000f9
-- 022:ff41c6000000000000000000000000000000d000c6000000000000000000000000000000c000c60000000000000000000000000000008000c6000000000000000000000000000000a000c6000000000000000000d000c6000000000000000000a000c60000000000000000000000000000008000c60000000000000000000000000000006000c6000000000000000000000000000000f000c40000000000000000000000000000006000c60000000000000000008000c6000000000000000000
-- 023:af41c60024000000000000000000000000000000000000000000000000000000000000008000c60000000000000000006000c60000000000000000000000000000000000000000008000c6000000000000000000000000000000000000000000a000c6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 024:a4f146000000000000000000000000000000800046000000000000000000000000000000600046000000000000000000000000000000f00044000000000000000000000000000000f00044000000000000000000f00044000000000000000000f00044000000000000000000000000000000d00044000000000000000000000000000000c00044000000000000000000000000000000800044000000000000000000000000000000a00044000000000000000000a00044000000000000000000
-- 025:000000000000600035f00035000000000000800035000000000000800037000000000000a00035000000000000a00037000000000000a00037000000000000a00035000000000000a00037800037600037500037800037600037500037f00035f00035000000c00035800035000000000000a00035000000000000500037000000000000600037000000000000f00035000000000000600037000000000000f00035000000000000600037500037f00035d00035b00035f00035600037a00037
-- 026:488195000000f000ff000000400095000000f000ff000000400093000000f000ff000000400095000000f000ff0000004aa195000000f000ff000000400095000000f000ff000000400093000000f000ff000000400095000000f000ff0000004aa195000000f000ff000000400095000000f000ff000000400093000000f000ff000000400095000000f000ff0000004aa195000000f000ff000000400095000000f000ff000000400093000000f000ff0000004000f94000f94000f94000f9
-- 027:400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000400093000000f000ff0000004000f9000000f000ff000000
-- 028:af41c6f000c65000c8e000c6000000000000000000000000000000000000000000000000000000000000000000000000d000c40000000000000000000000000000000000000000008000c4000000000000000000000000000000000000000000000300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 029:a00035e00035500037800037000000000000000000000000000000000000000000000000000000000000000000000000a00035000000000000000000000000000000000000000000b00035000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 030:400093000000f000ff0000004000f9000000400093400093000000000000f000ff0000004000f90000000000000000000000000000000000000000004000f9000000000000000000400093000000000000000000f000fff000fff000fff000ff000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 031:4f4146000000800046000000b00046000000f00046000000462146000000800046000000b00046000000f000460000004f4146000000800046000000b00046000000f00046000000462146000000800046000000b00046000000f000460000004f4146000000800046000000a00046000000d00046000000462146000000800046000000a00046000000d000460000004f4146000000800046000000a00046000000d00046000000862146000000a00046000000d00046000000600048000000
-- 032:400035000000000000000000000000000000000000000000100000000000000000000000000000000000b00033000000400035000000000000000000400035000000000000000000000000000000000000000000100000000000000000000000a00035000000000000000000000000000000000000000000100000000000000000000000000000000000b00035000000a00035000000000000000000a00035000000000000000000000000000000000000000000800035000000000000000000
-- 033:b881ed0000000000000000004000df0000004000df000000b000c30000000000000000009000a3000000b000df000000baa0e50000000000000000004000df0000004000df000000b000c3000000000000000000b000df000000b000df000000baa0e50000000000000000004000df0000004000df000000b000e3000000000000000000b000df000000b000df000000baa0e50000000000000000004000df0000004000df000000b000c3000000000000000000b000a3000000b000df000000
-- 034:64f196000000000000000000800096000000000000000000b00094000000400096000000600096000000d00096000000b00096000000000000000000a00096000000f00096000000a00096000000000000000000800096000000000000000000a00096000000000000000000800096000000000000000000a00096000000800096000000a00096000000b00096000000400096000000000000000000d00094000000400096000000a00096000000800096000000600096000000800096000000
-- 035:44b246000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000d00044000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e00044000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000900046000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 036:a000a20000008000a20000000000000000008000a20000000000000000008000a20000000000000000008000a2000000a000a2000000d000a2000000000000000000d000a2000000000000000000d000a2000000000000000000d000a2000000d000a20000006000a20000000000000000006000a20000000000000000006000a20000000000000000006000a20000006000a20000008000a20000000000000000008000a2000000d000a20000000000000000005000a4000000000000000000
-- 037:4881ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff0000004000ff4000ff4000ff0000004000ff0000004000ff4000ff4000ff4000ff
-- 038:a4a196000000b00096000000800098000000d00096000000a00096000000b00096000000800098000000d00096000000d00096000000f00096000000a00096000000800096000000d00096000000f00096000000a00096000000800096000000800096000000a00096000000500096000000f00094000000600096000000800096000000500096000000f00094000000f00094000000600096000000d00096000000b00096000000a00096000000b00096000000800098000000f00096000000
-- 039:bf41c6000000d044c6000000b000c6000000d000c60000008140c6000000000000000000f000c6000000000000000000000000000000000000000000d000c6000000b000c6000000d000c6000000b000c60000008000c60000000000000000000000000000000000000000006000c60000008000c60000009000c6000000d000c60000004000c8000000000000000000000000000000000000000000f000c60000004000c80000006000c80000004000c8000000f000c60000006000c8000000
-- 040:447246000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000d00044000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e00044000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000900046000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 041:b410c4000000000000000000000000000000000000000000000000000000000000000000000000000000d000a40000008000a4000000000000000000f000c4000000000000000000000000000000000000000000000000000000000000000000a000c4000000000000000000000000000000000000000000000000000000000000000000000000000000d000c40000006440c4000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 042:483146000000800046000000b00046000000f00046000000431146000000800046000000b00046000000f00046000000483146000000800046000000b00046000000f00046000000431146000000800046000000b00046000000f00046000000483146000000800046000000a00046000000d00046000000431146000000800046000000a00046000000d00046000000483146000000800046000000a00046000000d00046000000831146000000a00046000000d00046000000600048000000
-- 043:a38196000000b00096000000800098000000d00096000000a00096000000b00096000000800098000000d00096000000d00096000000f00096000000a00096000000800096000000d00096000000f00096000000a00096000000800096000000800096000000a00096000000500096000000f00094000000600096000000800096000000500096000000f00094000000f00094000000600096000000d00096000000b00096000000a00096000000b00096000000800098000000f00096000000
-- 044:b410c4000000000000000000000000000000000000000000000000000000000000000000000000000000d000a40000008000a4000000000000000000f000c40000000000000000000000000000000000000000000000000000000000000000006000c6000000000000000000000000000000000000000000000000000000000000000000000000000000f000c4000000a440c6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 045:447246000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000d00044000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000f37244000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a3a244000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- </PATTERNS1>

-- <PATTERNS2>
-- 000:7aa146000000b00046000000e00046000000c00046000000900046000000b00046000000b00046000000e00046000000400048000000500048000000400048000000500048000000700048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 001:7472c60881000000000000000000000000009372c6000000000000000000000000000000b362c6000000000000000000000000000000f262c6000000000000000000000000000000b382c6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 002:0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004000ff0000004000ff0000004000eb0000004000eb0000004000eb000000010300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 003:fbb116000000000000000000f00026000000f00026000000000000000000f00026000000c00016000000000000000000c00026000000c00026000000000000000000c00026000000b00016000000000000000000700026000000700026000000000000000000700026000000700026000000b00026000000e00026000000900028000000e00026000000b00026000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 004:f472c404f0000000000000000000000000000000000000000000000000000000000000005000c60000000000000000000000000000000000000000000000000000000000000000007000c60000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000005000c6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 005:4881a50000004881ff0000004000ff0000004000ff0000000000004000ff4000ff0000004880a50000004000ff0000004000ff0000004000ff0000000000004000ff4000ff0000004881a50000004000ff0000004000ff0000004000ff0000004000ff0000004000ff0000004881a50000004000ff0000004000ff0000004881a54000ff4000ff0000004000ff000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 006:f00016000000000000000000f00026000000f00026000000000000f00026f00026000000c00016000000000000000000c00026000000c00026000000000000000000c00026000000b00016000000000000000000700026000000000000000000700026000000000000000000500028000000e00026000000500028000000c00028000000b00028000000700028000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 007:f000460000000000000000000cc1000000000000000000000aa100000000000000000000599048000000000000000000000000000000000000000000000000000000000000000000700048000000000000000000000000000000000000000000000000000000000000000000000000000000b00028000000700028000000c00028000000b00028000000700028000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 008:f426c60000000000000000000000000000000000000000000000000000000000000000005000c80000000000000000000000000000000000000000000000000000000000000000007000c8000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000010300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 009:738246000000000000000000000000000000000000000000000000000000000000000000900046000000000000000000000000000000000000000000000000000000000000000000b00046000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 010:9f41c60000007000c60000006000c6000000e000c40000004000c8000000000000000000000000000000e000a6000000000000000000c000a6c000a6c000a6000000b000c60000009000c6000000c000c6000000b000c60000007000c60000006000c60000007000c60000009000c6000000c000c4000000e000c4000000000000000000c000c40000007000c60000000000000000000000000000000000000000000000000000000000000000006000c6000000000000000000000000000000
-- 011:900037000000000000000000000000000000000000000000700037000000000000000000000000000000600017000000000000000000e00015e00015e00015000000e00015000000600017000000700017000000900017000000c00017000000900037000000000000000000000000000000000000000000700035000000000000000000000000000000900035000000000000000000000000000000000000000000000000000000000000000000c00035000000000000000000000000000000
-- 013:e472770aa100000000000000000000000000000000000000438279000000000000000000000000000000c47277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a47277000000000000000000000000000000000000000000000000000000000000000000000000000000c00077000000000000000000000000000000000000000000000000000000000000000000438279000000000000000000000000000000
-- 014:4771ff0000004000ff0000004000ff0000004000ff0000004000df0000004000ff4000ff4000ff0000004aa0ff0000004aa0ff0000004000ff0000004000ff0000004000ff0000004000df0000004000ff4000ff4000ff0000004aa0ff0000004aa0ff0000004000ff0000004000ff0000004000ff0000004000df0000004000ff4000ff4000ff0000004aa0ff0000004aa0ff0000004000ff0000004000ff0000004000ff0000004000df0000004000ff4000ff4000ff0000004aa0ff000000
-- 015:ef4144000000600046000000900046000000e00046000000400048000000e00046000000900046000000600046000000ef4144000000600046000000900046000000e00046000000400048000000e00046000000900046000000600046000000c00044000000400046000000700046000000c00046000000e00046000000c00046000000700046000000400046000000c00044000000400046000000700046000000c00046000000e00046000000c00046000000700046000000400046000000
-- 016:e4f115000000c00015000000e00015000000000000000000000000000000e00015000000000000000000e00015000000e00015000000c00015000000e00015000000000000000000000000000000e00015000000000000000000e00015000000700017000000c00017000000400017000000000000000000000000000000400017000000000000000000400017000000700017000000c00017000000400017000000000000000000000000000000400017000000000000000000700017000000
-- 017:4f4146000000700046000000c00046000000400048000000700048000000400048000000c00046000000700046000000400046000000700046000000c00046000000400048000000700048000000400048000000c00046000000700046000000b00044000000e00044000000700046000000b00046000000900048000000b00046000000700046000000e00044000000b00044000000e00044000000700046000000b00046000000900038000000b00036000000900038900038900038900038
-- 018:c00017000000700017000000400019000000000000000000000000000000400019000000000000000000700017000000c00017000000700017000000400019000000000000000000000000000000500019000000000000000000400019000000e00017000000700019000000b00017000000000000000000000000000000c00017000000000000000000b00017000000e00017000000700019000000b00017000000000000000000000000000000b00017000000000000000000b00017000000
-- 019:af4144000000e00044000000500046000000900046000000900048000000000000000000000000000000700048500048400048000000000000000000000000000000400048500048400048000000e00046000000400048000000c00046000000e00046000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 020:af4146000000e00046000000500048000000900048000000c00048000000000000000000000000000000c00048a00048900048000000000000000000000000000000900048700048900048000000700048000000500048000000700048000000900048a00048900048000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 021:e372770aa100000000000000000000000000c47277000000e37277000000000000000000000000000000436279000000e37277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e37277000000000000000000000000000000c47277000000e37277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 022:e24192000000400094000000500094000000700094000000e00092000000000000000000e00092000000000000000000e00092000000000000000000e00092000000000000000000e00092000000500094000000c00094000000900094000000e00092000000000000000000e00092000000000000000000e00092000000000000000000e00092000000000000000000e00092000000000000000000e00092000000000000000000e00092000000c00092a00092900092000000700094000000
-- 023:e372770aa100000000000000000000000000c47277000000e37277000000000000000000000000000000e2a277000000e37277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e37277000000000000000000000000000000c47277000000e37277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 024:9f4146000000700046000000600046000000700046000000900046000000000000000000e00046000000000000000000c00046000000000000000000c00046000000e00046000000400048000000000000000000500048000000000000400048e000460000000000000000000000000000000000000000000c31000000000000000000000a2100000000000000000000082100000000000000000000061100000000000000000000041100000000000000000000021100000000000000000000
-- 025:eff133000000600035000000900035000000400037000000000000000000e00035000000900035000000000000000000700035000000400035000000700035000000e00035000000000000000000900035000000700035000000000000000000500035000000000000000000000000000000000000000000039100000000000000000000038100000000000000000000027100000000000000000000016100000000000000000000014100000000000000000000012100000000000000000000
-- 026:4881ff4000ff4000db0000004000db0000004000c70000000000000000004441ff0000004440ff0000004000ff0000004881df0000004000db0000004000ff4000ff4000df0000004000db0000004000df0000000000000000004000ff0000004221f50000004000f50000004661f50000004000f50000004aa1f50000004000f50000004000f50000004000f50000004cc1f50000004000f50000004000f50000004000f50000004ff1f50000004000f50000004000f74000f74000f74000f7
-- 027:ef4144600046900046c00046400048000000000000000000000000000000000000000000000000000000000000000000000000000000c00046000000a00046000000700046000000900046000000000000000000500048000000000000000000ef4044600046900046c00046400048000000000000000000000000000000000000000000000000000000000000000000000000000000900046000000700046000000600046700046600046000000e00044000000f00044000000000000000000
-- 028:e2e2770ee1000cc1000aa1000881000661000441000221000ff100000000000000000000000000000000000000000000e00077000000000000000000000000000000000000000000f00077000000000000000000000000000000000000000000e000770ee1000cc1000aa1000881000661000441000221000ff100000000000000000000000000000000000000000000e00077000000000000000000000000000000000000000000f00077000000000000000000000000000000000000000000
-- 029:64f137000000000000000000e00035000000900037000000000000000000000000000000000000000000000000000000000000000000c00037000000000000000000000000000000d00037000000000000000000000000000000000000000000600037000000000000000000e00035000000900037000000000000000000000000000000000000000000000000000000000000000000c00037000000000000000000000000000000d00037000000000000000000000000000000000000000000
-- 030:43a27704f10000000000000000000000000000000000000000000000000000000000000000000000000000000000000063a277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000700077000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 031:ef4144600046900046c00046400048000000000000000000000000000000000000000000000000000000000000000000000000000000c00046000000a000460000007000460000009000460000000000000000005000480000000000000000005f4048400048e00046c00046900046000000000000000000000000000000000000000000000000000000000000000000900046000000700046000000900046000000c00046000000d00046000000900046000000d00046000000400048000000
-- 032:4aa1ff0000004000ff0000004000d50000004000c30000004000ff0000004000ff0000004000df0000004000df0000004000ff0000004000ff0000004000df0000004000df0000004000ff0000004000ff0000004000ff4000ff4000ff4000ff4aa0ff0000004000ff0000004000d50000004000c30000004000ff0000004000ff0000004000df0000004000df0000004000ff0000004000ff0000004000df0000004000df0000004000ff0000004000ff0000004000df0000004000df000000
-- 033:4f4136000000bd41340000007b3136000000ba3136000000482136000000b72134000000762136000000b52136000000441136000000b41034000000731136000000b00036000000421136000000b00034000000700036000000b000360000004f4136000000bd41340000007b3136000000ba3136000000482136000000b72134000000762136000000b52136000000441136000000b41034000000731136000000b00036000000421136000000b00034000000700036000000b00036000000
-- 034:84f1b600000064d1b600000093b1b600000083a1b60000008281b60000006271b60000009261b60000008251b60000008141b600000064d0b60000009131b600000083a0b60000008121b60000006270b60000009260b60000008250b600000084f1b600000064d1b6000000b3b1b600000083a1b60000008281b60000006271b6000000b261b60000008251b60000008141b600000064d0b6000000b131b600000083a0b60000008121b60000006270b6000000b260b60000008250b6000000
-- 035:400037000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e00035400037e00035c00035b00035000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 036:4881830000004000ff0000004000ff0000004000ff0000004aa0930000004000ff0000004000ff00000000000000000040a0830000004000ff0000004000ff0000004000ff0000004aa0830000004000ff0000004000ff00000000000000000040a0830000004000ff0000004000ff0000004000ff0000004aa0830000004000ff0000004000ff0000000000000000004000850000004000ff0000004000850000004000ff0000004000830000004000ff0000004000ff0000004000ff000000
-- 037:900035000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000800035000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 038:44727704f100000000000000000000000000000000000000000000000000000000000000500077000000000000000000400077000000000000000000000000000000000000000000000000000000000000000000400077500077400077f00075e00075000000000000000000000000000000000000000000000000000000000000000000c00075000000000000000000e00075000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 039:c472750f4100000000000000000000000000000000000000000000000000000000000000e00075000000000000000000c00075000000000000000000000000000000000000000000000000000000000000000000b00075c00075b00075800075b000750000000000000000000d41000000000c41000000000b41000000000a4100000000093100000000083100000000073100000000063100000000053100000000042100000000032100000000021100000000011100000000000000000000
-- 040:4000c4000000000000000000000000000000000000000000000000000000000000000000b000c4000000c000c4000000b000c4000000000000000000000000000000000000000000000000000000000000000000b000c4000000000000000000e000c4000000000000000000000000000000000000000000000000000000000000000000c000c4000000b000c40000009000c4000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 041:7000c40000000000000000000000000000000000000000000000000000000000000000004000c40000007000c40000009000c40000000000000000000000000000000000000000000000000000000000000000007000c40000009000c4000000b000c40000000000000000000000000000000000000000000000000000000000000000009000c40000007000c40000006000c4000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 042:8000c4000000000000000000000000000000000000000000000000000000000000000000b000c4000000c000c4000000b000c4000000000000000000000000000000000000000000000000000000000000000000b000c4000000000000000000e000c4000000000000000000000000000000000000000000000000000000000000000000c000c4000000b000c4000000c000c4000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 043:4000c6000000000000000000000000000000000000000000000000000000000000000000c000c40000004000c60000007000c60000000000000000000000000000006000c60000000000000000000000000000004000c6000000000000000000f000c4000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000b000c6000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 044:4f4136000000cd41340000007b3136000000ca3136000000482136000000c72134000000762136000000c52136000000441136000000c41034000000731136000000c00036000000421136000000c00034000000700036000000b00036000000ff4134000000bd41340000006b3136000000ba3136000000f82134000000b72134000000662136000000b52136000000441136000000b41034000000f31134000000b00036000000f21134000000b00034000000600036000000b00036000000
-- 045:458277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000f38275000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 046:43827704f100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000b47277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000f38277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 047:458277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000600077000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000937277007000000000000000000000000000000000000000000000000000000000000000000000000000000000000000b47277000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 048:900035000000000000000000000000000000000000000000000000000000000000000000900035000000c00035000000400037000000000000000000000000000000e00035000000000000000000000000000000c00035000000000000000000c00035000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000b00035000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- </PATTERNS2>

-- <PATTERNS3>
-- 000:bf4136000000900036000000700036000000e00036000000b14136000000900036000000700036000000e00036000000df4136000000b00036000000900036000000400038000000d14136000000b00036000000900036000000400038000000ef4146000000c00046000000a00046000000500048000000e14146000000c00046000000a000460000005000480000004f4148000000e00046000000c000460000007f4048000000400048000000e00046000000c00046000000e00046000000
-- 001:700035000000000000000000000000000000e00035000000700035000000000000000000000000000000000000000000900035000000000000000000000000000000400037000000900035000000000000000000000000000000000000000000a00035000000000000000000000000000000500037000000a00035000000000000000000000000000000000000000000c00035000000000000c00035400037000000e00035000000700037000000c00037000000000000000000700037000000
-- 002:eff1460000000000000000000000000000000dd1000000000cc1000000000bb1000000000aa100000000099100000000088100000000077100000000066100000000055100000000044100000000033100000000022100000000011100000000eff1480000000000000000000000000000000dd1000000000cc1000000000bb1000000000aa100000000099100000000088100000000077100000000066100000000055100000000044100000000033100000000022100000000011100000000
-- 003:900037000000700037000000600037000000e000350000009cc137000000700037000000600037000000e000350000009aa137000000700037000000600037000000e00035000000988137000000700037000000600037000000e0003500000094a1c40000007000c40000006000c4000000e000c20000009381c40000007000c40000006000c4000000e000c20000009261c40000007000c40000006000c4000000e000c20000009141c40000007000c40000006000c4000000e000c2000000
-- 004:e00046000000000000000000000000000000400048000000c00046000000000000000000000000000000c00046000000500048000000000000000000000000000000400048000000e00046000000000000000000900046000000000000000000e00046000000000000000000000000000000400048000000c00046000000000000000000000000000000c00046000000a00046000000000000000000c00046000000000000000000e00046000000000000000000000000000000000000000000
-- 005:e000b40000006000b60000009000b60000006000b6000000c000b40000004000b60000007000b60000004000b60000005000b40000009000b4000000c000b40000009000b4000000e000b40000006000b60000009000b4000000c000b4000000e000b40000006000b60000009000b60000006000b6000000c000b40000004000b60000007000b60000004000b6000000a000b40000007000b4000000c000b40000009000b4000000e000b40000009000b40000006000b40000009000b4000000
-- 006:e472c4000000000000000000000000000000000000000000c000c4000000000000000000000000000000000000000000a000c40000000000000000000000000000000000000000008692c40000000000000000000000000000000000000000009472c40000000000000000000000000000000000000000000000000000000000000000000000000000000000000000009472a4000000000000000000000000000000000000000000400093000000000000000000000000000000000000000000
-- </PATTERNS3>

-- <TRACKS>
-- 000:6c10008420000000000000000000000000000000000000000000000000000000000000000000000000000000000000002e0000
-- 001:ac2000c430000000000000000000000000000000000000000000000000000000000000000000000000000000000000000f0000
-- 002:ec30001d3094000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
-- 003:3550004950000000000000000000000000000000000000000000000000000000000000000000000000000000000000000f0000
-- 004:1803011803015460067d60860000000000000000000000000000000000000000000000000000000000000000000000002f0000
-- </TRACKS>

-- <TRACKS1>
-- 000:1c04805817021c0480982702b03e80b43e02bc3e80354e808945104945104945954945d6756a17d10e100000000000005f0000
-- 001:0680000682200682e80682e84690c94696e99a88209a8820b2b0000e9000b2ba20e20d20b2b220b202200000000000006e0000
-- </TRACKS1>

-- <TRACKS2>
-- 000:1803004416007416004416008416009826000000000000000000000000000000000000000000000000000000000000000001ff
-- 001:b03000b03e00054f002d4f00495fc5516fc5996f00996bd7c57e10067e580000000000000000000000000000000000006e0000
-- 002:2200002e80002295203a95202295e93a95202295e93a952a26a5e93aa52a2ea5e9d2b5eb08b52042c5206ab52013c5209e00ef
-- </TRACKS2>

-- <TRACKS3>
-- 000:180000301000000000000000000000000000000000000000000000000000000000000000000000000000000000000000fe0000
-- 001:581000581000000000000000000000000000000000000000000000000000000000000000000000000000000000000000ee0000
-- 002:700000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000ae0000
-- </TRACKS3>

-- <FLAGS>
-- 000:00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004040506070000000101010001010101080805060600000001010100010101010808000506000000010101000000000003030004050000000001000001000001030300040400000000000001010101010208000004000000000100000100010100000000000001010100010101010001000000000000010001000101000100000000000000000101010001010101000000000000000000000000000000000000000000000000000000000000000000000
-- </FLAGS>

-- <PALETTE>
-- 000:1a1c2c5d275db13e53ef7d57ffcd75a7f07038b76425717929366f3b5dc941a6f673eff7f4f4f494b0c2566c86333c57
-- </PALETTE>

-- <PALETTE1>
-- 000:1a1c2c5d275db13e53ef7d57ffcd75a7f07038b76425717929366f3b5dc941a6f673eff7f4f4f494b0c2566c86333c57
-- 001:1a1c2c5d275db13e53ef7d57ffcd75a7f07038b76425717929366f3b5dc941a6f673eff7f4f4f494b0c2566c86333c57
-- </PALETTE1>

