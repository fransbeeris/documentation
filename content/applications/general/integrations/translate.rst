================
Google Translate
================

*Google Translate* can be used to translate user generated text in the Odoo chatter. To translate a
user's text from another language click the :guilabel:`three dot` menu (ellipsis) to the right of
the chatter. Then select :guilabel:`Translate`. The content translates to the *language* set on the
user's preferences.

.. seealso::
   :ref:`language/change-user-language`

.. image:: translate/google-translate.png
   :align: center
   :alt: Google Translate present in an Odoo database's chatter.

Integration is simple with some configuration on *Google's Developer Console* and copying and
pasting an *API key* into Odoo.

Google API Console
==================

A majority of the setup for integrating *Google Translate* into Odoo is done with *Google*. Once the
following processes are complete an :guilabel:`API key` will be created to input in Odoo.

.. seealso::
   `Google Translate setup on Google <https://cloud.google.com/translate/docs/setup>`_

Create a new project
--------------------

To get started, go to the `Google API Console <https://console.developers.google.com>`_. Log in with
the *Google Workspace* account if there is one, otherwise log in with a personal Gmail account (this
should match the email address that has billing attached to it).

Next, click :guilabel:`Create Project` on the far right of the :guilabel:`OAuth consent screen`.

.. tip::
   If the *Google Developer Console* has existing projects, click the drop-down menu next to the
   :guilabel:`Google Cloud` icon and a pop-over appears. Next, click :guilabel:`New Project` in the
   top right of the pop-over.

On the :menuselection:`New Project` screen, rename the :guilabel:`Project name` to `Odoo Translate`
and browse for the :guilabel:`Location`. Set the :guilabel:`Location` as the *Google Workspace
organization*. If a personal Gmail account is being used, then leave the :guilabel:`Location` as
:guilabel:`No Organization`.

.. image:: translate/new-project.png
   :align: center
   :alt: Project Name and Location for Google OAuth.

Click on :guilabel:`Create` to finish this step.

API Library
-----------

Next, the :guilabel:`Cloud Translation API` needs to be installed on this newly created project.
Click :guilabel:`Library` in the left menu. Then search the term `Cloud Translation API` and click
into the result. This should be a *Google Enterprise API* labeled `Cloud Translation API`. Click
:guilabel:`Enable` to install the library on this project.

.. important::
   Using the *Google Translate* API requires a current billing account with `Google
   <https://https://myaccount.google.com/>`_.

Once a billing account is setup with *Google* and the library is enabled, click :guilabel:`Manage`
to finish configuration on the API.

Create Credentials
------------------

Now that the project is set up and the library is enabled, credentials need to be created. This
includes the *API key*. First, click :guilabel:`Credentials` in the left sidebar menu.

Then, click :guilabel:`Create Credentials` in the top menu and select :guilabel:`API key` from the
drop-down menu.

.. image:: translate/api-key.png
   :align: center
   :alt: Create an API key in the Google developer console.

Copy the :guilabel:`API key` for use in the next section.

.. warning::
   For security purposes, the usage of the *API key* can be restricted. Go to the :guilabel:`API
   restrictions` by clicking on :guilabel:`Edit API key` in the pop-over or on the listed
   :guilabel:`API key` on the :guilabel:`Credentials` page. Here, key restrictions can be set. This
   includes setting an application to restrict the use of the API key with and whether/which this
   *API key* can call any API.

   It is recommended that the Odoo Translate API be restricted to **only** allow requests from the
   configured database and to the `Cloud Translation API`.

   To add the website restriction, click :guilabel:`Websites` under the :guilabel:`Set an
   application restriction`. Then enter the address of the database *Google Translate* is being used
   in, by clicking on :guilabel:`Add`. Add the :abbr:`URL (Uniform Resource Locator)` and then click
   :guilabel:`Done`.

   To restrict use of the key to a selected API, first, select :guilabel:`Restrict key` under the
   :guilabel:`API restrictions` section. Then use the drop-down menu to choose the API being
   configured (`Cloud Translation API`).

.. tip::
   - Save the API Key: copy the API key and securely store it.
   - Do not share it publicly or expose it in client-side code.

Odoo set up
===========

To access the integration in Odoo, navigate to the :menuselection:`Settings app --> Discuss section
--> Message Translation`. Enter the :guilabel:`API key` into the field labeled :guilabel:`Paste your
API key`. :guilabel:`Save` the settings, and *Google Translate* can be used in any chatter
throughout the database.

.. image:: translate/odoo-config.png
   :align: center
   :alt: Odoo configuration of the API key from the *Google Developer Console*.
