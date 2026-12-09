fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'blue_k9'
author 'JustBlueDolphin'
description 'Player police K9 scent vision, skill-based colored smoke detection (players, vehicles, drops), human scent tracking, and optional K9 ped actions'
version '1.1.6'

files { 'stream/blue_k9_props.ytyp' }
data_file 'DLC_ITYP_REQUEST' 'stream/blue_k9_props.ytyp'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/logic.lua',
}

client_scripts {
    'bridge/client.lua',
    'client/training_props.lua',
    'client/vfx.lua',
    'client/k9_ped.lua',
    'client/scent.lua',
    'client/menu.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'bridge/server.lua',
    'server/db.lua',
    'server/residual.lua',
    'server/tracking.lua',
    'server/training_props.lua',
    'server/main.lua',
}

-- oxmysql is server-only and loaded via @oxmysql above; never list server-only resources in dependencies.
-- qbx_core / qb-core / es_extended, ox_inventory, ox_target, and illenium-appearance are detected at runtime.
dependencies {
    'ox_lib',
}
