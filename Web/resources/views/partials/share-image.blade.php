@php($shareImage = $site['og_image_url'] ?? asset('images/farmmantra-share.png'))
<meta property="og:image" content="{{ $shareImage }}">
<meta property="og:image:alt" content="{{ $site['site_name'] ?? 'Farmmantra' }}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:image" content="{{ $shareImage }}">
