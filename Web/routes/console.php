<?php

use Illuminate\Foundation\Inspiring;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Schedule;

Artisan::command('inspire', function () {
    $this->comment(Inspiring::quote());
})->purpose('Display an inspiring quote');

Schedule::command('farmmantra:operational-alerts')->dailyAt('08:00')->timezone('Africa/Kampala')->withoutOverlapping();
Schedule::command('farmmantra:notification-reminders')->everyMinute()->withoutOverlapping(5);
